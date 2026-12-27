//! The AppKit backend of macOS. Each ztk window is an `NSWindow` with a
//! content view of a class that the backend makes at run time. The view
//! hosts a `CAMetalLayer`, and the render thread of the window draws into
//! its drawables with a Metal renderer of its own. A window delegate, also
//! made at run time, turns the close button, a resize, a scale change, and
//! the key window into events. The frame clock is the display link of the
//! view (macOS 14 and later), or a timer at 60 Hz on an older system. The
//! link runs only between a `requestFrame` and the `frame` event that
//! answers it.
//!
//! AppKit runs on the main thread, so the UI thread of ztk is the main
//! thread. `wait` gets the next `NSEvent` with a time limit and sends it
//! to the application, so the window frame and the menus of AppKit work.
//! A callback that adds an event while `wait` blocks posts an empty
//! application event, which ends the wait.
//!
//! The view gives the keys, the pointer, and the scroll wheel.
//! `mackeys.zig` maps the key codes and the modifier flags. A tracking
//! area of the view gives the motion with no button down, the leave, and
//! the cursor updates. Each pointer position also goes to the render
//! thread with `Window.feedPointer`.
//!
//! While the core has text input on, a key goes through
//! `interpretKeyEvents:`, and the view adopts `NSTextInputClient`.
//! `macime.zig` decides whether an answer of the input method is a
//! `preedit`, a `commit`, or the key event as before. A text of an event
//! lives until the `poll` after the one that gives the event.
//!
//! `appearance` gives the dark mode of `NSApp.effectiveAppearance` and
//! `NSColor.controlAccentColor` in sRGB. An observer of the key path
//! `effectiveAppearance` and of `NSSystemColorsDidChangeNotification`
//! gives an `appearance` event when either changes. The scale of a window
//! comes from `windowDidChangeBackingProperties:`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const objc = @import("../../sys/objc.zig");
const coretext = @import("coretext.zig");
const geom = @import("../../base/geom.zig");
const event = @import("../../base/event.zig");
const plat = @import("../platform.zig");
const loop = @import("../../loop.zig");
const metal = @import("../../render/metal.zig");
const Event = event.Event;
const Window = plat.Window;
const Platform = plat.Platform;
const Frame = @import("../../scene.zig").Frame;
const Backdrop = @import("../../scene.zig").Backdrop;
const Target = @import("../../render/thread.zig").Target;
const Atlas = @import("../../text/atlas.zig").Atlas;
const mackeys = @import("mackeys.zig");
const Pasteboard = @import("pasteboard.zig").Pasteboard;
const macime = @import("macime.zig");
const Ime = macime.Ime;
const textdoc = @import("../textdoc.zig");
const nsmenu = @import("nsmenu.zig");
const macdock = @import("macdock.zig");
const access = @import("access.zig");
const mactray = @import("mactray.zig");
const machotkey = @import("machotkey.zig");
const macdialog = @import("macdialog.zig");
const macdrag = @import("macdrag.zig");
const macshare = @import("macshare.zig");
const macspell = @import("macspell.zig");
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

const NSPoint = extern struct { x: f64, y: f64 };
const NSSize = extern struct { w: f64, h: f64 };
const NSRect = extern struct { origin: NSPoint, size: NSSize };
const NSRange = extern struct { location: usize, length: usize };
const not_found: usize = std.math.maxInt(isize);

extern "c" fn pthread_main_np() c_int;
extern "Foundation" const NSDefaultRunLoopMode: Id;
extern "Foundation" const NSRunLoopCommonModes: Id;
extern "AppKit" const NSAppearanceNameAqua: Id;
extern "AppKit" const NSAppearanceNameDarkAqua: Id;
extern "AppKit" const NSSystemColorsDidChangeNotification: Id;
extern "AppKit" const NSPasteboardTypeString: Id;
extern "CoreGraphics" const kCGColorSpaceSRGB: *const anyopaque;
extern "CoreGraphics" fn CGColorSpaceCreateWithName(name: *const anyopaque) ?*anyopaque;
extern "CoreGraphics" fn CGColorSpaceRelease(space: *anyopaque) void;

// NSWindowStyleMask: titled, closable, miniaturizable, resizable.
const style_mask: usize = 1 | 2 | 4 | 8;
const backing_buffered: usize = 2;
const activation_regular: isize = 0;
const event_mask_any: u64 = std.math.maxInt(u64);
const event_application_defined: usize = 15;

/// The state of one window. `window` is the ztk window that the core sees,
/// and its `impl` points back here.
pub const Win = struct {
    /// macOS has no place of its own for a new window, so the backend
    /// centers it. Until the user moves or resizes the window, a size
    /// request of the app centers it again, so the window does not grow
    /// to the right of the center when its first layout changes its size.
    auto_center: bool = true,
    /// The scale of the pinch of the trackpad since its start (ztk#2422).
    pinch_scale: f32 = 1,
    owner: *AppKit,
    window: Window,
    ns_window: Id,
    view: Id,
    delegate: Id,
    layer: Id,
    /// The display link, or the timer of a system with no display link.
    link: ?Id = null,
    timer: ?Id = null,
    frame_wanted: bool = false,
    renderer: *metal.Metal,
    /// The atlas page that the draws read. The patches of each frame fill it.
    atlas: Atlas,
    /// The shape of the pointer over the view, an `NSCursor`.
    cursor: plat.Cursor = .default,
    /// The keysym of each key code that is down, so a release has the
    /// keysym of its press.
    down_syms: [128]u32 = @splat(0),
    /// The input method: on for a text widget with the focus, the box of
    /// the widget in logical pixels, and the composition.
    ime_on: bool = false,
    ime_rect: geom.Rect = .{},
    /// The insert cursor of the focused text widget (`textCaret`), in
    /// logical pixels of the window; h 0 when it is out of view.
    caret_rect: geom.Rect = .{},
    ime: Ime,
    /// The selected text of the text widget with the focus, and true when
    /// the widget accepts typed text: what the Services of macOS get and
    /// give back (ztk#1075).
    sel_text: std.ArrayListUnmanaged(u8) = .empty,
    sel_editable: bool = false,
    /// The menu bar of the window (`toplevel -menu`), or 0.
    bar: plat.MenuId = 0,
    /// The kinds of data that the window accepts from drags (ztk#62).
    drop_types: plat.DropTypes = .{},
    /// The content view of the window: the views of the materials, and
    /// the view of the layer above them (ztk#1073).
    container: Id,
    /// One NSVisualEffectView for each backdrop of the last frame, and
    /// the backdrops that they show.
    effects: std.ArrayListUnmanaged(Id) = .empty,
    backdrops: std.ArrayListUnmanaged(Backdrop) = .empty,
    /// The widgets in the title bar (`ztk::titlebar`): the height of the
    /// bar in points, 0 when the system has it, the height of the title
    /// bar of the system, and the boxes of the widgets, where a press
    /// goes to the widgets and not to a move of the window.
    tb_h: f64 = 0,
    tb_sys: f64 = 0,
    tb_holes: std.ArrayListUnmanaged(geom.Rect) = .empty,
};

/// The name of the app in the menu bar, the Dock, and the items About,
/// Hide, and Quit, such as the name of a project of `ztk run`. Null keeps
/// the name of the program or of its bundle. `init` applies it, before
/// the menu bar exists.
pub var app_title: ?[]const u8 = null;

/// Gives the process and the main bundle the name `t`. The menu bar takes
/// the name of the bundle; an unbundled program has a dictionary that can
/// change, and a bundle keeps its own name.
fn setTitle(t: []const u8) void {
    const name = objc.tempString(t);
    const info = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSProcessInfo").?, "processInfo", .{});
    objc.call(fn (Id, Sel, Id) callconv(.c) void, info, "setProcessName:", .{name});
    const bundle = objc.call(fn (Class, Sel) callconv(.c) ?Id, objc.class("NSBundle").?, "mainBundle", .{}) orelse return;
    const dict = objc.call(fn (Id, Sel) callconv(.c) ?Id, bundle, "infoDictionary", .{}) orelse return;
    if (!objc.call(fn (Id, Sel, Sel) callconv(.c) bool, dict, "respondsToSelector:", .{objc.sel("setObject:forKey:")})) return;
    objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, dict, "setObject:forKey:", .{ name, objc.tempString("CFBundleName") });
}

pub const AppKit = struct {
    gpa: std.mem.Allocator,
    /// The accessible nodes of the core, for VoiceOver (`macos/access.zig`).
    access_tree: ?plat.AccessTree = null,
    app: Id,
    view_class: Class,
    delegate_class: Class,
    events: std.ArrayListUnmanaged(Event) = .empty,
    /// The service of the last `shared` event, until the next poll.
    share_service: [128]u8 = undefined,
    /// True while `wait` blocks in `nextEventMatchingMask`.
    waiting: bool = false,
    /// True when an empty event to end the wait is posted and not yet taken.
    woken: bool = false,
    /// True from a wake of another thread (#827) to the dispatch of its
    /// event: the sends of a thread before that post one event.
    thread_woken: std.atomic.Value(bool) = .init(false),
    windows: u32 = 0,
    /// The windows that are open, for the events of the whole program.
    wins: std.ArrayListUnmanaged(*Win) = .empty,
    /// The observer of the appearance, an object of a class made at run time.
    /// The frame at once of a window in a live resize (`setLiveResize`).
    live_resize: ?plat.LiveResize = null,
    /// The text engine of the system, made at the first use.
    coretext: ?*coretext.CoreText = null,
    observer: ?Id = null,
    /// The clipboard: the general pasteboard.
    clip: Pasteboard,
    /// The texts of the events of the last poll, and of the events since.
    texts_given: std.ArrayListUnmanaged([]u8) = .empty,
    texts_new: std.ArrayListUnmanaged([]u8) = .empty,
    /// The native menus, and the windows of their events: the window of a
    /// post while it is open, and the key window for the bar.
    menus: *nsmenu.Menus = undefined,
    post_win: ?*Win = null,
    key_win: ?*Win = null,
    /// The Dock icon: its badge, its progress bar, and a request for attention.
    dock: macdock.Dock = .{},
    /// The delegate of NSApp, for the menu of the Dock icon, and that menu.
    app_delegate: ?Id = null,
    dock_menu: plat.MenuId = 0,
    /// The status items of the menu bar.
    trays: *mactray.Trays = undefined,
    /// The global shortcuts of `ztk::hotkey` (`machotkey.zig`).
    hotkeys: machotkey.Hotkeys = undefined,

    pub fn init(gpa: std.mem.Allocator) !*AppKit {
        resize_trace = std.c.getenv(resize_trace_env) != null;
        // AppKit makes windows only on the main thread.
        if (pthread_main_np() == 0) return error.NotMainThread;
        const pool = objc.Pool.push();
        defer pool.pop();
        if (app_title) |t| setTitle(t);
        const app = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSApplication") orelse return error.NoAppKit, "sharedApplication", .{});
        _ = objc.call(fn (Id, Sel, isize) callconv(.c) bool, app, "setActivationPolicy:", .{activation_regular});
        // The arguments of the program are no files to open: `ztk app.tcl`
        // gives no `<<OpenFile>>` of app.tcl.
        {
            const k = objc.tempString("NSTreatUnknownArgumentsAsOpen");
            const v = objc.tempString("NO");
            const dict = objc.call(fn (Class, Sel, Id, Id) callconv(.c) Id, objc.class("NSDictionary").?, "dictionaryWithObject:forKey:", .{ v, k });
            const defaults = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSUserDefaults").?, "standardUserDefaults", .{});
            objc.call(fn (Id, Sel, Id) callconv(.c) void, defaults, "registerDefaults:", .{dict});
        }
        // The delegate gets the URLs and the files that the system opens
        // in the app (ztk#904). AppKit gives the URLs only to a delegate
        // that it has at `finishLaunching`; the launch gives them from the
        // run loop, after this.
        const delegate = objc.new(appDelegateClass());
        objc.send(app, "setDelegate:", .{delegate});
        objc.call(fn (Id, Sel) callconv(.c) void, app, "finishLaunching", .{});
        // The Services menu lists the services of text: a view sends the
        // selected text and gets text back (ztk#1075).
        {
            const types = objc.call(fn (Class, Sel, Id) callconv(.c) Id, objc.class("NSArray").?, "arrayWithObject:", .{NSPasteboardTypeString});
            objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, app, "registerServicesMenuSendTypes:returnTypes:", .{ types, types });
        }
        const a = try gpa.create(AppKit);
        errdefer gpa.destroy(a);
        a.* = .{ .gpa = gpa, .app = app, .view_class = viewClass(), .delegate_class = delegateClass(), .clip = Pasteboard.general() };
        a.observe();
        objc.setData(delegate, a);
        a.app_delegate = delegate;
        a.menus = try nsmenu.Menus.init(gpa, .{ .ctx = a, .menu = menuEvent, .command = appCommand, .key = menuKey });
        a.menus.show(0);
        errdefer a.menus.deinit();
        a.trays = try mactray.Trays.init(gpa, .{ .ctx = a, .action = trayAction });
        a.hotkeys = machotkey.Hotkeys.init(gpa, .{ .ctx = a, .pressed = hotkeyPressed });
        return a;
    }

    pub fn deinit(a: *AppKit) void {
        if (a.coretext) |c| c.deinit();
        a.freeTexts(&a.texts_given);
        a.freeTexts(&a.texts_new);
        a.texts_given.deinit(a.gpa);
        a.texts_new.deinit(a.gpa);
        if (a.observer) |o| {
            const key = objc.nsString("effectiveAppearance");
            defer objc.release(key);
            objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, a.app, "removeObserver:forKeyPath:", .{ o, key });
            objc.send(notificationCenter(), "removeObserver:", .{o});
            objc.setData(o, null);
            objc.release(o);
        }
        a.wins.deinit(a.gpa);
        a.trays.deinit();
        a.hotkeys.deinit();
        a.dock.deinit();
        if (a.app_delegate) |d| {
            objc.send(a.app, "setDelegate:", .{@as(?Id, null)});
            objc.setData(d, null);
            objc.release(d);
        }
        a.menus.deinit();
        a.events.deinit(a.gpa);
        a.gpa.destroy(a);
    }

    pub fn platform(a: *AppKit) Platform {
        return .{ .ptr = a, .vtable = &vtable, .live = true, .thread_safe_draw = true, .native_menus = true };
    }

    const vtable: Platform.VTable = .{
        .name = "macos",
        .setAccessTree = vSetAccessTree,
        .accessFocus = vAccessFocus,
        .announce = vAnnounce,
        .deinit = vDeinit,
        .textSystem = vTextSystem,
        .nativeLook = vNativeLook,
        .systemMomentum = vSystemMomentum,
        .setLiveResize = vSetLiveResize,
        .createWindow = vCreateWindow,
        .destroyWindow = vDestroyWindow,
        .setWindowDark = vSetWindowDark,
        .setTitle = vSetTitle,
        .requestSize = vRequestSize,
        .setMinSize = vSetMinSize,
        .requestFrame = vRequestFrame,
        .wait = vWait,
        .wake = vWake,
        .poll = vPoll,
        .nowUs = vNowUs,
        .target = vTarget,
        .external_images = true,
        .setCursor = vSetCursor,
        .appearance = vAppearance,
        .reducedMotion = vReducedMotion,
        .setWindowState = vSetWindowState,
        .setVisible = vSetVisible,
        .dropTypes = vDropTypes,
        .clipboardSet = vClipboardSet,
        .clipboardGet = vClipboardGet,
        .textInput = vTextInput,
        .spellCheck = vSpellCheck,
        .spellSuggest = vSpellSuggest,
        .spellCorrect = vSpellCorrect,
        .spellLearn = vSpellLearn,
        .textContext = vTextContext,
        .textCaret = vTextCaret,
        .textSelection = vTextSelection,
        .menuSet = vMenuSet,
        .menuEntrySet = vMenuEntrySet,
        .menuDrop = vMenuDrop,
        .setMenuBar = vSetMenuBar,
        .postMenu = vPostMenu,
        .unpostMenu = vUnpostMenu,
        .setMenuHandler = vSetMenuHandler,
        .taskbarSet = vTaskbarSet,
        .attention = vAttention,
        .macDockMenu = vDockMenu,
        .macTabbing = vTabbing,
        .macTitlebar = vTitlebar,
        .titlebarArea = vTitlebarArea,
        .macLookUp = vLookUp,
        .setMaterials = vSetMaterials,
        .trayCreate = vTrayCreate,
        .hotkeyAdd = vHotkeyAdd,
        .hotkeyRemove = vHotkeyRemove,
        .traySet = vTraySet,
        .setIcon = vSetIcon,
        .trayDrop = vTrayDrop,
        .fileDialog = vFileDialog,
        .messageBox = vMessageBox,
        .colorDialog = vColorDialog,
        .fontPanel = vFontPanel,
        .dragStart = vDragStart,
        .shareShow = vShareShow,
        .windowOrigin = vWindowOrigin,
        .screenSize = vScreenSize,
        .moveWindow = vMoveWindow,
        .windowZoomed = vWindowZoomed,
    };

    // ---- The tray ----

    fn vTrayCreate(ptr: *anyopaque, win: *Window, icon: plat.TrayIcon, template: bool, tooltip: []const u8) plat.TrayId {
        return self(ptr).trays.create(winOf(win), icon, template, tooltip);
    }

    /// `wm iconphoto`: the icon of the Dock, as Tk's Aqua port does, since
    /// a window of macOS has no icon of its own. An app bundle with an icon
    /// (CFBundleIconFile or CFBundleIconName) keeps it.
    fn vSetIcon(_: *anyopaque, _: *Window, icons: []const plat.TrayIcon, _: bool) void {
        const pool = objc.Pool.push();
        defer pool.pop();
        const bundle = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSBundle").?, "mainBundle", .{});
        for ([_][]const u8{ "CFBundleIconFile", "CFBundleIconName" }) |k| {
            const key = objc.nsString(k);
            defer objc.release(key);
            if (objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, bundle, "objectForInfoDictionaryKey:", .{key}) != null) return;
        }
        const img = mactray.dockImageOf(icons) orelse return;
        defer objc.release(img);
        const app = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSApplication").?, "sharedApplication", .{});
        objc.call(fn (Id, Sel, Id) callconv(.c) void, app, "setApplicationIconImage:", .{img});
    }

    fn vTraySet(ptr: *anyopaque, id: plat.TrayId, icon: plat.TrayIcon, template: bool, tooltip: []const u8, menu: plat.MenuId) void {
        const a = self(ptr);
        const ns: ?Id = if (a.menus.menus.get(menu)) |m| m.ns else null;
        a.trays.set(id, icon, template, tooltip, ns);
    }

    fn vTrayDrop(ptr: *anyopaque, id: plat.TrayId) void {
        self(ptr).trays.drop(id);
    }

    fn vHotkeyAdd(ptr: *anyopaque, win: *Window, m: event.Mods, sym: u32) plat.HotkeyId {
        return self(ptr).hotkeys.add(winOf(win), m, sym);
    }

    fn vHotkeyRemove(ptr: *anyopaque, id: plat.HotkeyId) void {
        self(ptr).hotkeys.remove(id);
    }

    fn hotkeyPressed(ctx: *anyopaque, owner: *anyopaque, id: plat.HotkeyId) void {
        const w: *Win = @ptrCast(@alignCast(owner));
        self(ctx).push(.{ .hotkey = .{ .window = &w.window, .id = id } });
    }

    fn trayAction(ctx: *anyopaque, owner: *anyopaque, id: plat.TrayId, action: event.TrayAction) void {
        const w: *Win = @ptrCast(@alignCast(owner));
        self(ctx).push(.{ .tray = .{ .window = &w.window, .id = id, .action = action } });
    }

    // ---- The Dock ----

    fn vTaskbarSet(ptr: *anyopaque, _: *Window, state: plat.Taskbar) void {
        self(ptr).dock.set(state);
    }

    fn vAttention(ptr: *anyopaque, _: *Window, critical: bool) void {
        self(ptr).dock.setAttention(critical);
    }

    // ---- The direct APIs of macOS ----

    /// The menu of the Dock icon. NSApp asks its delegate with
    /// `applicationDockMenu:` each time the Dock shows the menu.
    fn vDockMenu(ptr: *anyopaque, id: plat.MenuId) void {
        const a = self(ptr);
        a.dock_menu = id;
    }

    fn onDockMenu(delegate: Id, _: Sel, _: Id) callconv(.c) ?Id {
        const a: *AppKit = @ptrCast(@alignCast(objc.getData(delegate) orelse return null));
        const m = a.menus.menus.get(a.dock_menu) orelse return null;
        return m.ns;
    }

    /// The URLs of a scheme of the app, and the files of its types, that
    /// the system opens in the app: an `open` event for each, with the
    /// path of a file URL.
    fn onOpenURLs(delegate: Id, _: Sel, _: Id, urls: Id) callconv(.c) void {
        const a: *AppKit = @ptrCast(@alignCast(objc.getData(delegate) orelse return));
        const n = objc.call(fn (Id, Sel) callconv(.c) usize, urls, "count", .{});
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const url = objc.call(fn (Id, Sel, usize) callconv(.c) Id, urls, "objectAtIndex:", .{i});
            const file = objc.call(fn (Id, Sel) callconv(.c) bool, url, "isFileURL", .{});
            const s = objc.call(fn (Id, Sel) callconv(.c) ?Id, url, if (file) "path" else "absoluteString", .{}) orelse continue;
            const text = a.keepText(objc.utf8(s)) orelse continue;
            a.push(.{ .open = .{ .text = text, .file = file } });
        }
    }

    /// A click on the icon of the Dock. With no visible window, the script
    /// gets the command `reopen` (`::tk::mac::ReopenApplication`), as in
    /// Tk on macOS: an app that hid its window on close shows it again.
    fn onReopen(delegate: Id, _: Sel, _: Id, visible: bool) callconv(.c) bool {
        const a: *AppKit = @ptrCast(@alignCast(objc.getData(delegate) orelse return true));
        if (!visible) a.push(.{ .app_command = .{ .command = .reopen } });
        return true;
    }

    fn appDelegateClass() Class {
        if (objc.class("ZtkAppDelegate")) |c| return c;
        const b = objc.ClassBuilder.begin("NSObject", "ZtkAppDelegate").?;
        _ = b.protocol("NSApplicationDelegate");
        b.method("applicationDockMenu:", @ptrCast(&onDockMenu), "@@:@");
        b.method("application:openURLs:", @ptrCast(&onOpenURLs), "v@:@@");
        b.method("applicationShouldHandleReopen:hasVisibleWindows:", @ptrCast(&onReopen), "c@:@c");
        return b.finish();
    }

    /// NSWindowTabbingModeAutomatic, Preferred, and Disallowed are 0, 1, and 2.
    fn vTabbing(_: *anyopaque, win: *Window, mode: plat.Tabbing, group: []const u8) void {
        const w = winOf(win);
        objc.send(w.ns_window, "setTabbingMode:", .{@as(isize, @backingInt(mode))});
        const g = objc.nsString(group);
        defer objc.release(g);
        objc.send(w.ns_window, "setTabbingIdentifier:", .{g});
    }

    /// Look Up: `showDefinitionForAttributedString:atPoint:` of the view,
    /// which is flipped, so x, y of the window are its points. The text has
    /// the system font of 13 points, as the text of the macOS look.
    fn vLookUp(_: *anyopaque, win: *Window, text: []const u8, x: f32, y: f32) void {
        const w = winOf(win);
        const font = objc.call(fn (Class, Sel, f64) callconv(.c) Id, objc.class("NSFont").?, "systemFontOfSize:", .{13});
        const key = objc.nsString("NSFont");
        defer objc.release(key);
        const attrs = objc.call(fn (Class, Sel, Id, Id) callconv(.c) Id, objc.class("NSDictionary").?, "dictionaryWithObject:forKey:", .{ font, key });
        const s = objc.nsString(text);
        defer objc.release(s);
        const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSAttributedString").?, "alloc", .{});
        const as = objc.call(fn (Id, Sel, Id, Id) callconv(.c) Id, alloc, "initWithString:attributes:", .{ s, attrs });
        defer objc.release(as);
        objc.call(fn (Id, Sel, Id, NSPoint) callconv(.c) void, w.view, "showDefinitionForAttributedString:atPoint:", .{ as, NSPoint{ .x = x, .y = y } });
    }

    fn vTitlebar(_: *anyopaque, win: *Window, tb: plat.Titlebar) f32 {
        const w = winOf(win);
        // NSWindowStyleMaskFullSizeContentView.
        const full: usize = 1 << 15;
        const mask = objc.call(fn (Id, Sel) callconv(.c) usize, w.ns_window, "styleMask", .{});
        objc.send(w.ns_window, "setStyleMask:", .{if (tb.fullsize) mask | full else mask & ~full});
        objc.send(w.ns_window, "setToolbarStyle:", .{@as(isize, @backingInt(tb.style))});
        objc.send(w.ns_window, "setTitlebarAppearsTransparent:", .{tb.transparent});
        // NSWindowTitleVisible 0, NSWindowTitleHidden 1.
        objc.send(w.ns_window, "setTitleVisibility:", .{@as(isize, if (tb.title) 0 else 1)});
        // The content view may change its size with the style mask and
        // the window does not: the resize event of ztk comes from here.
        onResize(objc.call(fn (Id, Sel) callconv(.c) Id, w.ns_window, "delegate", .{}), undefined, undefined);
        if (!tb.fullsize) return 0;
        // The part of the content under the title bar: the content view
        // less the content layout rect.
        const frame = objc.callStruct(NSRect, w.view, "frame");
        const layout = objc.callStruct(NSRect, w.ns_window, "contentLayoutRect");
        return @floatCast(@max(frame.size.h - layout.size.h, 0));
    }

    fn vTitlebarArea(_: *anyopaque, win: *Window, area: plat.TitlebarArea) plat.TitlebarSlots {
        const w = winOf(win);
        // NSWindowStyleMaskFullSizeContentView.
        const full: usize = 1 << 15;
        const mask = objc.call(fn (Id, Sel) callconv(.c) usize, w.ns_window, "styleMask", .{});
        const on = area.height >= 0;
        objc.send(w.ns_window, "setStyleMask:", .{if (on) mask | full else mask & ~full});
        objc.send(w.ns_window, "setTitlebarAppearsTransparent:", .{on});
        // NSWindowTitleVisible 0, NSWindowTitleHidden 1.
        objc.send(w.ns_window, "setTitleVisibility:", .{@as(isize, if (on) 1 else 0)});
        w.tb_holes.clearRetainingCapacity();
        if (!on) {
            w.tb_h = 0;
            w.tb_sys = 0;
            onResize(w.delegate, undefined, undefined);
            return .{};
        }
        w.tb_holes.appendSlice(w.owner.gpa, area.holes) catch {};
        // The title bar of the system: the content view less the content
        // layout rect.
        const frame = objc.callStruct(NSRect, w.view, "frame");
        const lay = objc.callStruct(NSRect, w.ns_window, "contentLayoutRect");
        w.tb_sys = @max(frame.size.h - lay.size.h, 0);
        w.tb_h = @max(w.tb_sys, area.height);
        placeWindowButtons(w);
        onResize(w.delegate, undefined, undefined);
        // The widgets start after the zoom button.
        var left: f64 = 0;
        if (windowButton(w, 2)) |zoom| {
            const r = objc.callStruct(NSRect, zoom, "frame");
            left = r.origin.x + r.size.w + 8;
        }
        return .{ .height = @floatCast(w.tb_h), .left = @floatCast(left), .right = 0 };
    }

    /// The button close (0), minimize (1), or zoom (2) of a window.
    fn windowButton(w: *Win, which: usize) ?Id {
        return objc.call(fn (Id, Sel, usize) callconv(.c) ?Id, w.ns_window, "standardWindowButton:", .{which});
    }

    /// In a bar taller than the title bar of the system, the window
    /// buttons go to the middle of its height. AppKit lays them out again
    /// at a resize, so `onResize` calls this again.
    fn placeWindowButtons(w: *Win) void {
        if (w.tb_h <= w.tb_sys) return;
        const close = windowButton(w, 0) orelse return;
        const bar_view = objc.call(fn (Id, Sel) callconv(.c) ?Id, close, "superview", .{}) orelse return;
        const container = objc.call(fn (Id, Sel) callconv(.c) ?Id, bar_view, "superview", .{}) orelse return;
        const win_frame = objc.callStruct(NSRect, w.ns_window, "frame");
        // The container of the title bar, with the full height of the bar,
        // at the top of the window (AppKit counts y from the bottom).
        var c = objc.callStruct(NSRect, container, "frame");
        c.size.h = w.tb_h;
        c.origin.y = win_frame.size.h - w.tb_h;
        objc.call(fn (Id, Sel, NSRect) callconv(.c) void, container, "setFrame:", .{c});
        var b = objc.callStruct(NSRect, bar_view, "frame");
        b.size.h = w.tb_h;
        b.origin.y = 0;
        objc.call(fn (Id, Sel, NSRect) callconv(.c) void, bar_view, "setFrame:", .{b});
        for (0..3) |i| {
            const btn = windowButton(w, i) orelse continue;
            var r = objc.callStruct(NSRect, btn, "frame");
            r.origin.y = @round((w.tb_h - r.size.h) / 2);
            objc.call(fn (Id, Sel, NSRect) callconv(.c) void, btn, "setFrame:", .{r});
        }
    }

    /// A press of the left button on the bar of `ztk::titlebar`, outside
    /// its widgets: it moves the window, and a double click zooms or
    /// minimizes it, as the setting "Double-click a window's title bar
    /// to" says. True when the press was on the bar.
    fn barPress(w: *Win, ev: Id) bool {
        if (w.tb_h <= 0) return false;
        if (objc.call(fn (Id, Sel) callconv(.c) isize, ev, "buttonNumber", .{}) != 0) return false;
        const p = pointIn(w, ev);
        if (p.y < 0 or p.y >= w.tb_h) return false;
        const x: f32 = @floatCast(p.x);
        const y: f32 = @floatCast(p.y);
        for (w.tb_holes.items) |r| {
            const rx: f32 = @floatFromInt(r.x);
            const ry: f32 = @floatFromInt(r.y);
            if (x >= rx and x < rx + @as(f32, @floatFromInt(r.w)) and y >= ry and y < ry + @as(f32, @floatFromInt(r.h))) return false;
        }
        if (objc.call(fn (Id, Sel) callconv(.c) isize, ev, "clickCount", .{}) == 2) {
            const defaults = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSUserDefaults").?, "standardUserDefaults", .{});
            const v = objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, defaults, "stringForKey:", .{objc.tempString("AppleActionOnDoubleClick")});
            const action = if (v) |s| objc.utf8(s) else "Maximize";
            if (std.mem.eql(u8, action, "Minimize")) {
                objc.send(w.ns_window, "performMiniaturize:", .{@as(?Id, null)});
            } else if (!std.mem.eql(u8, action, "None")) {
                objc.send(w.ns_window, "performZoom:", .{@as(?Id, null)});
            }
            return true;
        }
        objc.send(w.ns_window, "performWindowDragWithEvent:", .{ev});
        return true;
    }

    /// The NSVisualEffectMaterial of each material of the scene.
    fn nsMaterial(m: @import("../../scene.zig").Material) isize {
        return switch (m) {
            .none, .window => 12, // windowBackground
            .titlebar => 3,
            .selection => 4,
            .menu => 5,
            .popover => 6,
            .sidebar => 7,
            .header => 10,
            .sheet => 11,
            .hud => 13,
            .tooltip => 17,
            .content => 18,
            .@"under-window" => 21,
            .@"under-page" => 22,
        };
    }

    /// The views of the materials under the holes of the last frame: one
    /// NSVisualEffectView for each, under the view of the layer, with the
    /// blending of behind-window and the state of the key window. The
    /// layer and the window stop being opaque while a material shows.
    /// Reduce transparency of the system turns a material into its solid
    /// color in AppKit.
    fn vSetMaterials(ptr: *anyopaque, win: *Window, list: []const Backdrop) void {
        const a = self(ptr);
        const w = winOf(win);
        if (list.len == w.backdrops.items.len and std.mem.eql(u8, std.mem.sliceAsBytes(list), std.mem.sliceAsBytes(w.backdrops.items))) return;
        const pool = objc.Pool.push();
        defer pool.pop();
        w.backdrops.clearRetainingCapacity();
        w.backdrops.appendSlice(a.gpa, list) catch return;
        while (w.effects.items.len > list.len) {
            const e = w.effects.pop().?;
            objc.send(e, "removeFromSuperview", .{});
            objc.release(e);
        }
        const scale: f64 = @max(w.window.scale, 0.01);
        const bounds = objc.callStruct(NSRect, w.container, "bounds");
        for (list, 0..) |bd, i| {
            if (i == w.effects.items.len) {
                const e = objc.new(objc.class("NSVisualEffectView").?);
                // NSVisualEffectBlendingModeBehindWindow 0, NSVisualEffectStateFollowsWindowActiveState 0.
                objc.send(e, "setBlendingMode:", .{@as(isize, 0)});
                objc.send(e, "setState:", .{@as(isize, 0)});
                objc.send(e, "setWantsLayer:", .{true});
                // NSWindowBelow -1: under the view of the layer.
                objc.call(fn (Id, Sel, Id, isize, ?Id) callconv(.c) void, w.container, "addSubview:positioned:relativeTo:", .{ e, -1, w.view });
                w.effects.append(a.gpa, e) catch {
                    objc.send(e, "removeFromSuperview", .{});
                    objc.release(e);
                    return;
                };
            }
            const e = w.effects.items[i];
            objc.send(e, "setMaterial:", .{nsMaterial(bd.material)});
            // The rect cut to the clip, in points from the bottom left.
            const x0 = @max(bd.rect[0], bd.clip[0]);
            const y0 = @max(bd.rect[1], bd.clip[1]);
            const x1 = @min(bd.rect[0] + bd.rect[2], bd.clip[0] + bd.clip[2]);
            const y1 = @min(bd.rect[1] + bd.rect[3], bd.clip[1] + bd.clip[3]);
            const fw: f64 = @max(x1 - x0, 0) / scale;
            const fh: f64 = @max(y1 - y0, 0) / scale;
            const frame = NSRect{ .origin = .{ .x = x0 / scale, .y = bounds.size.h - y1 / scale }, .size = .{ .w = fw, .h = fh } };
            objc.send(e, "setFrame:", .{frame});
            if (objc.call(fn (Id, Sel) callconv(.c) ?Id, e, "layer", .{})) |layer| {
                var r: f32 = 0;
                for (bd.radii) |v| r = @max(r, v);
                objc.send(layer, "setCornerRadius:", .{@as(f64, r) / scale});
                objc.send(layer, "setMasksToBounds:", .{r > 0});
            }
        }
        const opaque_ = list.len == 0;
        objc.send(w.layer, "setOpaque:", .{opaque_});
        objc.send(w.ns_window, "setOpaque:", .{opaque_});
        const bg = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSColor").?, if (opaque_) "windowBackgroundColor" else "clearColor", .{});
        objc.send(w.ns_window, "setBackgroundColor:", .{bg});
    }

    // ---- The native menus ----

    fn vMenuSet(ptr: *anyopaque, menu: *const plat.Menu) void {
        self(ptr).menus.set(menu);
    }

    fn vMenuEntrySet(ptr: *anyopaque, id: plat.MenuId, index: u32, entry: *const plat.MenuEntry) void {
        self(ptr).menus.entrySet(id, index, entry);
    }

    fn vMenuDrop(ptr: *anyopaque, id: plat.MenuId) void {
        self(ptr).menus.drop(id);
    }

    fn vSetMenuBar(ptr: *anyopaque, win: *Window, id: plat.MenuId) void {
        const a = self(ptr);
        const w = winOf(win);
        w.bar = id;
        if (a.key_win == w) a.menus.show(id);
    }

    fn vPostMenu(ptr: *anyopaque, win: *Window, id: plat.MenuId, at: geom.Point, entry: i32) void {
        const a = self(ptr);
        const w = winOf(win);
        const before = a.post_win;
        a.post_win = w;
        defer a.post_win = before;
        // The view is flipped, so the point is in the view as the core gives it.
        a.menus.post(w.view, id, .{ .x = at.x, .y = at.y }, entry);
    }

    fn vUnpostMenu(ptr: *anyopaque, id: plat.MenuId) void {
        self(ptr).menus.unpost(id);
    }

    fn vSetMenuHandler(ptr: *anyopaque, h: plat.MenuHandler) void {
        self(ptr).menus.handler = h;
    }

    /// A `menu` event, for the window of the post or the key window.
    fn menuEvent(ctx: *anyopaque, id: plat.MenuId, entry: i32, action: event.MenuAction) void {
        const a = self(ctx);
        // A menu of a tray can open with no key window, in an app that
        // lives in the menu bar.
        const w = a.post_win orelse a.key_win orelse (if (a.wins.items.len > 0) a.wins.items[0] else return);
        a.push(.{ .menu = .{ .window = &w.window, .menu = id, .entry = entry, .action = action } });
    }

    fn appCommand(ctx: *anyopaque, command: event.AppCommand) void {
        self(ctx).push(.{ .app_command = .{ .command = command } });
    }

    /// A key equivalent chose an item: the key goes to the key window as
    /// a key that no menu took.
    fn menuKey(ctx: *anyopaque, ev: Id) void {
        const w = self(ctx).key_win orelse return;
        objc.send(w.view, "keyDown:", .{ev});
    }

    fn vDragStart(ptr: *anyopaque, win: *Window, d: plat.DragData) plat.DragAction {
        const a = self(ptr);
        return macdrag.run(a.gpa, a.app, winOf(win).view, d);
    }

    fn vShareShow(ptr: *anyopaque, win: ?*Window, anchor: geom.Rect, items: plat.ShareItems) plat.ShareResult {
        const w = win orelse return .failed;
        return if (macshare.show(winOf(w).view, anchor, items, ptr, &onShared)) .ok else .failed;
    }

    fn onShared(ptr: *anyopaque, service: ?[]const u8) void {
        const a = self(ptr);
        const name = service orelse "";
        const n = @min(name.len, a.share_service.len);
        @memcpy(a.share_service[0..n], name[0..n]);
        a.push(.{ .shared = .{ .status = if (service != null) .done else .cancelled, .service = a.share_service[0..n] } });
    }

    fn vFileDialog(_: *anyopaque, gpa: std.mem.Allocator, opts: *const plat.FileDialog) ?plat.FileDialogResult {
        const parent: ?Id = if (opts.parent) |win| winOf(win).ns_window else null;
        return macdialog.run(gpa, opts, parent);
    }

    fn vMessageBox(_: *anyopaque, opts: *const plat.MessageBox) ?plat.MessageBox.Button {
        const parent: ?Id = if (opts.parent) |win| winOf(win).ns_window else null;
        return macdialog.messageBox(opts, parent);
    }

    fn vColorDialog(_: *anyopaque, _: std.mem.Allocator, opts: *const plat.ColorDialog) ?@import("../../base/geom.zig").Color {
        return macdialog.colorDialog(opts);
    }

    fn vFontPanel(ptr: *anyopaque, opts: ?*const plat.FontDialog) void {
        if (opts) |o| macdialog.fontPanelShow(o, .{ .ctx = ptr, .f = onFontPanel }) else macdialog.fontPanelHide();
    }

    /// A change of the font panel becomes a `font_panel` event. The family
    /// lives in one buffer, so a new change takes the place of a change
    /// that waits in the queue.
    fn onFontPanel(ptr: *anyopaque, c: macdialog.PanelChange) void {
        const a = self(ptr);
        const e: Event = .{ .font_panel = .{ .closed = c.closed, .family = c.family, .size = c.size, .bold = c.bold, .italic = c.italic, .underline = c.underline, .overstrike = c.overstrike } };
        if (!c.closed) for (a.events.items) |*q| if (q.* == .font_panel and !q.font_panel.closed) {
            q.* = e;
            return;
        };
        a.push(e);
    }

    fn vClipboardSet(ptr: *anyopaque, typ: []const u8, data: []const u8) void {
        self(ptr).clip.set(typ, data);
    }

    fn vClipboardGet(ptr: *anyopaque, gpa: std.mem.Allocator, typ: []const u8) ?[]u8 {
        return self(ptr).clip.get(gpa, typ);
    }

    fn vSetAccessTree(ptr: *anyopaque, hook: plat.AccessTree) void {
        const a = self(ptr);
        a.access_tree = hook;
        the_access = a;
        access.resolve = accessCtx;
    }

    fn vAccessFocus(_: *anyopaque, win: *Window, id: u64) void {
        access.focus(winOf(win).view, id);
    }

    fn vAnnounce(_: *anyopaque, _: *Window, text: []const u8, politeness: plat.Politeness) void {
        access.announce(text, politeness);
    }

    /// The backend for the elements of VoiceOver.
    var the_access: ?*AppKit = null;

    fn accessCtx(view: Id) ?access.Ctx {
        const a = the_access orelse return null;
        const hook = a.access_tree orelse return null;
        const w = dataOf(view) orelse return null;
        return .{ .win = &w.window, .hook = hook, .gpa = a.gpa };
    }

    fn onAccessChildren(view: Id, _: Sel) callconv(.c) ?Id {
        return access.children(view);
    }

    fn self(ptr: *anyopaque) *AppKit {
        return @ptrCast(@alignCast(ptr));
    }

    /// Adds an event. During a wait, an empty application event ends it.
    fn push(a: *AppKit, e: Event) void {
        a.events.append(a.gpa, e) catch return;
        if (a.waiting and !a.woken) {
            a.woken = true;
            postWake(a.app);
        }
    }

    // ---- Windows ----

    fn vCreateWindow(ptr: *anyopaque, opts: plat.WindowOptions) anyerror!*Window {
        const a = self(ptr);
        const pool = objc.Pool.push();
        defer pool.pop();
        const renderer = try metal.Metal.init(a.gpa, .{});
        errdefer renderer.deinit();
        const w = try a.gpa.create(Win);
        errdefer a.gpa.destroy(w);

        const rect = NSRect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = @floatFromInt(opts.size.w), .h = @floatFromInt(opts.size.h) } };
        const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSWindow").?, "alloc", .{});
        const ns_window = objc.call(fn (Id, Sel, NSRect, usize, usize, bool) callconv(.c) Id, alloc, "initWithContentRect:styleMask:backing:defer:", .{ rect, style_mask, backing_buffered, false });
        // The backend releases the window itself, in destroyWindow.
        objc.send(ns_window, "setReleasedWhenClosed:", .{false});
        if (opts.dark) setDark(ns_window, true);

        const view_alloc = objc.call(fn (Class, Sel) callconv(.c) Id, a.view_class, "alloc", .{});
        const view = objc.call(fn (Id, Sel, NSRect) callconv(.c) Id, view_alloc, "initWithFrame:", .{rect});
        const layer = objc.new(objc.class("CAMetalLayer").?);
        objc.send(layer, "setDevice:", .{renderer.device});
        objc.send(layer, "setPixelFormat:", .{@as(usize, metal.pixel_bgra8)});
        objc.send(layer, "setFramebufferOnly:", .{true});
        objc.send(layer, "setOpaque:", .{true});
        if (CGColorSpaceCreateWithName(kCGColorSpaceSRGB)) |space| {
            objc.send(layer, "setColorspace:", .{space});
            CGColorSpaceRelease(space);
        }
        // During a live resize the old image stays at the top left until a
        // new frame arrives, and is not stretched.
        const gravity = objc.nsString("topLeft");
        defer objc.release(gravity);
        objc.send(layer, "setContentsGravity:", .{gravity});
        // A layer-hosting view: the layer first, then wantsLayer.
        objc.send(view, "setLayer:", .{layer});
        objc.send(view, "setWantsLayer:", .{true});
        // The content view holds the views of the materials under the
        // view of the layer: a layer-hosting view has no subviews.
        const container_alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSView").?, "alloc", .{});
        const container = objc.call(fn (Id, Sel, NSRect) callconv(.c) Id, container_alloc, "initWithFrame:", .{rect});
        // NSViewWidthSizable 2 | NSViewHeightSizable 16.
        objc.send(view, "setAutoresizingMask:", .{@as(usize, 18)});
        objc.send(container, "addSubview:", .{view});
        objc.send(ns_window, "setContentView:", .{container});
        _ = objc.call(fn (Id, Sel, Id) callconv(.c) bool, ns_window, "makeFirstResponder:", .{view});
        addTracking(view);

        const delegate = objc.new(a.delegate_class);
        objc.send(ns_window, "setDelegate:", .{delegate});

        w.* = .{
            .owner = a,
            .ime = .init(a.gpa),
            .window = .{ .size = opts.size },
            .ns_window = ns_window,
            .view = view,
            .container = container,
            .delegate = delegate,
            .layer = layer,
            .renderer = renderer,
            .atlas = Atlas.init(a.gpa),
        };
        w.window.impl = w;
        objc.setData(view, w);
        objc.setData(delegate, w);
        w.window.scale = @floatCast(objc.call(fn (Id, Sel) callconv(.c) f64, ns_window, "backingScaleFactor", .{}));
        objc.send(layer, "setContentsScale:", .{@as(f64, w.window.scale)});
        startClock(w);

        vSetTitle(ptr, &w.window, if (opts.title.len > 0) opts.title else "ztk");
        objc.send(ns_window, "center", .{});
        objc.send(ns_window, "makeKeyAndOrderFront:", .{@as(?Id, null)});
        objc.send(a.app, "activateIgnoringOtherApps:", .{true});
        a.windows += 1;
        a.wins.append(a.gpa, w) catch {};
        // The first frame needs no clock tick.
        a.push(.{ .frame = .{ .window = &w.window, .time_us = nowUs() } });
        return &w.window;
    }

    fn vDestroyWindow(ptr: *anyopaque, win: *Window) void {
        const a = self(ptr);
        const w = winOf(win);
        access.forget(w.view);
        a.hotkeys.removeOwner(w);
        const pool = objc.Pool.push();
        defer pool.pop();
        // No event of the window stays in the queue.
        var i: usize = 0;
        while (i < a.events.items.len) {
            if (a.events.items[i].window() == win) _ = a.events.orderedRemove(i) else i += 1;
        }
        if (a.key_win == w) {
            a.key_win = null;
            a.menus.show(0);
        }
        if (a.post_win == w) a.post_win = null;
        a.trays.dropOwner(w);
        if (w.link) |l| {
            objc.send(l, "invalidate", .{});
            objc.release(l);
        }
        if (w.timer) |t| {
            objc.send(t, "invalidate", .{});
            objc.release(t);
        }
        objc.setData(w.view, null);
        objc.setData(w.delegate, null);
        objc.send(w.ns_window, "setDelegate:", .{@as(?Id, null)});
        objc.send(w.ns_window, "close", .{});
        objc.release(w.ns_window);
        objc.release(w.delegate);
        objc.release(w.view);
        for (w.effects.items) |e| objc.release(e);
        w.effects.deinit(a.gpa);
        w.backdrops.deinit(a.gpa);
        w.sel_text.deinit(a.gpa);
        w.tb_holes.deinit(a.gpa);
        objc.release(w.container);
        objc.release(w.layer);
        w.renderer.deinit();
        w.atlas.deinit();
        w.ime.deinit();
        a.gpa.destroy(w);
        a.windows -|= 1;
        for (a.wins.items, 0..) |x, k| if (x == w) {
            _ = a.wins.swapRemove(k);
            break;
        };
    }

    fn vDeinit(ptr: *anyopaque) void {
        self(ptr).deinit();
    }

    fn vSetTitle(_: *anyopaque, win: *Window, title: []const u8) void {
        const w = winOf(win);
        const s = objc.nsString(title);
        defer objc.release(s);
        objc.send(w.ns_window, "setTitle:", .{s});
    }

    fn vRequestSize(_: *anyopaque, win: *Window, size: geom.Size) void {
        const w = winOf(win);
        // The window delegate answers with windowDidResize: and a resize event.
        objc.send(w.ns_window, "setContentSize:", .{NSSize{ .w = @floatFromInt(size.w), .h = @floatFromInt(size.h) }});
        if (w.auto_center) objc.send(w.ns_window, "center", .{});
    }

    /// AppKit gives the frame of a window from the bottom left of the main
    /// screen, with y up: the top of the client area is the height of that
    /// screen less the top of the frame or of the content rectangle. The frame is that of
    /// now, also after a tile or a move of the system, which sends no event
    /// that the core reads.
    fn vWindowOrigin(_: *anyopaque, win: *Window) ?plat.Platform.WindowPlace {
        const w = winOf(win);
        const sh = (mainScreen() orelse return null).h;
        const frame = objc.callStruct(NSRect, w.ns_window, "frame");
        const c = objc.callStruct1(NSRect, NSRect, w.ns_window, "contentRectForFrameRect:", frame);
        return .{
            .frame = .{ .x = @intFromFloat(@round(frame.origin.x)), .y = @intFromFloat(@round(sh - (frame.origin.y + frame.size.h))) },
            .client = .{ .x = @intFromFloat(@round(c.origin.x)), .y = @intFromFloat(@round(sh - (c.origin.y + c.size.h))) },
        };
    }

    /// The size of the main screen in points: the one with the menu bar,
    /// whose top left corner is the place 0 0 of `wm geometry`.
    fn mainScreen() ?NSSize {
        const screens = objc.call(fn (Id, Sel) callconv(.c) ?Id, objc.class("NSScreen").?, "screens", .{}) orelse return null;
        if (objc.call(fn (Id, Sel) callconv(.c) usize, screens, "count", .{}) == 0) return null;
        const main = objc.call(fn (Id, Sel, usize) callconv(.c) Id, screens, "objectAtIndex:", .{0});
        return objc.callStruct(NSRect, main, "frame").size;
    }

    fn vScreenSize(_: *anyopaque) ?geom.Size {
        const s = mainScreen() orelse return null;
        return .{ .w = @intFromFloat(@round(s.w)), .h = @intFromFloat(@round(s.h)) };
    }

    /// `wm geometry +X+Y`: AppKit keeps the title bar of a window on a
    /// screen, so a place far outside gives the nearest one that it allows.
    fn vMoveWindow(_: *anyopaque, win: *Window, frame: geom.Point) void {
        const w = winOf(win);
        const s = mainScreen() orelse return;
        w.auto_center = false;
        objc.send(w.ns_window, "setFrameTopLeftPoint:", .{NSPoint{ .x = @floatFromInt(frame.x), .y = s.h - @as(f64, @floatFromInt(frame.y)) }});
    }

    fn vWindowZoomed(_: *anyopaque, win: *Window) bool {
        return zoomed(winOf(win));
    }

    /// AppKit compares the frame with the largest one that the window may
    /// have, so it says yes for a window of a fixed size: such a one is
    /// never zoomed.
    fn zoomed(w: *Win) bool {
        const resizable: usize = 1 << 3; // NSWindowStyleMaskResizable
        if (objc.call(fn (Id, Sel) callconv(.c) usize, w.ns_window, "styleMask", .{}) & resizable == 0) return false;
        return objc.call(fn (Id, Sel) callconv(.c) bool, w.ns_window, "isZoomed", .{});
    }

    fn vSetMinSize(_: *anyopaque, win: *Window, size: geom.Size) void {
        const w = winOf(win);
        objc.send(w.ns_window, "setContentMinSize:", .{NSSize{ .w = @floatFromInt(size.w), .h = @floatFromInt(size.h) }});
    }

    fn vNowUs(_: *anyopaque) i64 {
        return nowUs();
    }

    fn nowUs() i64 {
        return loop.system_clock.now(null);
    }

    // ---- The frame clock ----

    fn startClock(w: *Win) void {
        if (objc.call(fn (Id, Sel, Sel) callconv(.c) bool, w.view, "respondsToSelector:", .{objc.sel("displayLinkWithTarget:selector:")})) {
            const link = objc.call(fn (Id, Sel, Id, Sel) callconv(.c) Id, w.view, "displayLinkWithTarget:selector:", .{ w.view, objc.sel("ztkTick:") });
            _ = objc.call(fn (Id, Sel) callconv(.c) Id, link, "retain", .{});
            objc.send(link, "setPaused:", .{true});
            const run_loop = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSRunLoop").?, "mainRunLoop", .{});
            objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, link, "addToRunLoop:forMode:", .{ run_loop, NSRunLoopCommonModes });
            w.link = link;
        }
    }

    fn vRequestFrame(_: *anyopaque, win: *Window) void {
        const w = winOf(win);
        if (w.frame_wanted) return;
        w.frame_wanted = true;
        if (w.link) |l| {
            objc.send(l, "setPaused:", .{false});
        } else if (w.timer == null) {
            const t = objc.call(fn (Class, Sel, f64, Id, Sel, ?Id, bool) callconv(.c) Id, objc.class("NSTimer").?, "scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:", .{ 1.0 / 60.0, w.view, objc.sel("ztkTick:"), null, false });
            w.timer = objc.call(fn (Id, Sel) callconv(.c) Id, t, "retain", .{});
        }
    }

    fn tick(w: *Win) void {
        if (w.timer) |t| {
            objc.release(t);
            w.timer = null;
        }
        if (!w.frame_wanted) return;
        w.frame_wanted = false;
        if (w.link) |l| objc.send(l, "setPaused:", .{true});
        w.owner.push(.{ .frame = .{ .window = &w.window, .time_us = nowUs() } });
    }

    // ---- The wait and the poll ----

    fn vWait(ptr: *anyopaque, timeout_us: ?i64) void {
        const a = self(ptr);
        if (a.events.items.len > 0) return;
        const pool = objc.Pool.push();
        defer pool.pop();
        const date_class = objc.class("NSDate").?;
        const until = if (timeout_us) |us|
            objc.call(fn (Class, Sel, f64) callconv(.c) Id, date_class, "dateWithTimeIntervalSinceNow:", .{@as(f64, @floatFromInt(@max(us, 0))) / 1e6})
        else
            objc.call(fn (Class, Sel) callconv(.c) Id, date_class, "distantFuture", .{});
        a.waiting = true;
        const ev = nextEvent(a.app, until);
        a.waiting = false;
        if (ev) |e| a.dispatch(e);
    }

    fn vSetLiveResize(ptr: *anyopaque, hook: plat.LiveResize) void {
        self(ptr).live_resize = hook;
    }

    /// The Aqua sheet of the modern theme (themes/aqua-macos.css).
    fn vNativeLook(_: *anyopaque) ?[]const u8 {
        return "macos";
    }

    /// AppKit sends the momentum of a trackpad fling as scroll events.
    fn vSystemMomentum(_: *anyopaque) bool {
        return true;
    }

    fn vTextSystem(ptr: *anyopaque) ?@import("../../text/system.zig").System {
        const a = self(ptr);
        if (a.coretext == null) a.coretext = coretext.CoreText.init(a.gpa);
        const c = a.coretext orelse return null;
        return c.backend();
    }

    fn vPoll(ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void {
        const a = self(ptr);
        // The texts of the events that the last poll gave are no longer in use.
        a.freeTexts(&a.texts_given);
        std.mem.swap(std.ArrayListUnmanaged([]u8), &a.texts_given, &a.texts_new);
        const pool = objc.Pool.push();
        defer pool.pop();
        const past = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSDate").?, "distantPast", .{});
        // The events that wait now, and no more, so a busy stream of events
        // cannot keep the UI thread here.
        var n: u32 = 0;
        while (n < 256) : (n += 1) {
            const ev = nextEvent(a.app, past) orelse break;
            a.dispatch(ev);
        }
        try out.appendSlice(gpa, a.events.items);
        a.events.clearRetainingCapacity();
    }

    fn nextEvent(app: Id, until: Id) ?Id {
        return objc.call(fn (Id, Sel, u64, Id, Id, bool) callconv(.c) ?Id, app, "nextEventMatchingMask:untilDate:inMode:dequeue:", .{ event_mask_any, until, NSDefaultRunLoopMode, true });
    }

    fn dispatch(a: *AppKit, ev: Id) void {
        const kind = objc.call(fn (Id, Sel) callconv(.c) usize, ev, "type", .{});
        if (kind == event_application_defined) {
            // The empty event of `push`, or of `vWake`.
            a.woken = false;
            a.thread_woken.store(false, .release);
            return;
        }
        objc.send(a.app, "sendEvent:", .{ev});
    }

    /// The wake of another thread (#827): an empty event in the queue of
    /// the app ends `nextEventMatchingMask`. `postEvent:atStart:` is safe
    /// from any thread; the pool frees the event of this thread.
    fn vWake(ptr: *anyopaque) void {
        const a = self(ptr);
        if (a.thread_woken.swap(true, .acq_rel)) return;
        const pool = objc.Pool.push();
        defer pool.pop();
        postWake(a.app);
    }

    fn postWake(app: Id) void {
        const ev = objc.call(fn (Class, Sel, usize, NSPoint, usize, f64, isize, ?Id, i16, isize, isize) callconv(.c) ?Id, objc.class("NSEvent").?, "otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:", .{ event_application_defined, NSPoint{ .x = 0, .y = 0 }, 0, 0, 0, null, 0, 0, 0 }) orelse return;
        objc.call(fn (Id, Sel, Id, bool) callconv(.c) void, app, "postEvent:atStart:", .{ ev, false });
    }

    // ---- Drawing ----

    fn vTarget(_: *anyopaque, win: *Window) Target {
        return .{ .ctx = winOf(win), .draw = drawFrame };
    }

    /// Draws one frame on the render thread of the window. Metal and the
    /// drawables of a `CAMetalLayer` work from any thread.
    fn drawFrame(ctx: *anyopaque, frame: *const Frame) anyerror!void {
        const w: *Win = @ptrCast(@alignCast(ctx));
        for (frame.patches.items) |p| try w.atlas.applyPatch(p);
        w.renderer.syncExternals(&w.atlas);
        try w.renderer.drawLayer(w.layer, &frame.scene, &w.atlas);
        if (resize_trace) traceFrame(w, frame);
    }

    /// `ZTK_RESIZE_TRACE=1`: a line on stderr for each frame that shows,
    /// for the test of the live resize (tests/mac-live-resize.sh).
    const resize_trace_env = "ZTK_RESIZE_TRACE";
    var resize_trace: bool = false;

    fn traceFrame(w: *Win, frame: *const Frame) void {
        const main = objc.call(fn (Class, Sel) callconv(.c) bool, objc.class("NSThread").?, "isMainThread", .{});
        const live = objc.call(fn (Id, Sel) callconv(.c) bool, w.ns_window, "inLiveResize", .{});
        const txn = objc.call(fn (Id, Sel) callconv(.c) bool, w.layer, "presentsWithTransaction", .{});
        const want_w: u32 = @intFromFloat(@round(@as(f32, @floatFromInt(w.window.size.w)) * w.window.scale));
        const want_h: u32 = @intFromFloat(@round(@as(f32, @floatFromInt(w.window.size.h)) * w.window.scale));
        std.debug.print("resize-trace main={d} live={d} txn={d} frame={d}x{d} window={d}x{d}\n", .{ @intFromBool(main), @intFromBool(live), @intFromBool(txn), frame.scene.width, frame.scene.height, want_w, want_h });
    }

    // ---- Input ----

    fn addTracking(view: Id) void {
        // mouseEnteredAndExited, mouseMoved, cursorUpdate, activeAlways (the
        // hover of a window that is not the key window, as on the other
        // systems), and inVisibleRect, so the area follows the size of the view.
        const options: usize = 0x01 | 0x02 | 0x04 | 0x80 | 0x200;
        const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSTrackingArea").?, "alloc", .{});
        const zero = NSRect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = 0, .h = 0 } };
        const area = objc.call(fn (Id, Sel, NSRect, usize, Id, ?Id) callconv(.c) Id, alloc, "initWithRect:options:owner:userInfo:", .{ zero, options, view, null });
        objc.send(view, "addTrackingArea:", .{area});
        objc.release(area);
    }

    fn timeMs(ev: Id) u32 {
        const s = objc.call(fn (Id, Sel) callconv(.c) f64, ev, "timestamp", .{});
        return @truncate(@as(u64, @intFromFloat(@max(s, 0) * 1000)));
    }

    fn flagsOf(ev: Id) u64 {
        return objc.call(fn (Id, Sel) callconv(.c) u64, ev, "modifierFlags", .{});
    }

    fn pressedButtons() u64 {
        return objc.call(fn (Class, Sel) callconv(.c) u64, objc.class("NSEvent").?, "pressedMouseButtons", .{});
    }

    /// The position of a mouse event in the view, in logical pixels from
    /// the top left (the view is flipped).
    fn pointIn(w: *Win, ev: Id) NSPoint {
        const p = objc.call(fn (Id, Sel) callconv(.c) NSPoint, ev, "locationInWindow", .{});
        return objc.call(fn (Id, Sel, NSPoint, ?Id) callconv(.c) NSPoint, w.view, "convertPoint:fromView:", .{ p, null });
    }

    fn keyEvent(w: *Win, ev: Id, pressed: bool) void {
        const code = objc.call(fn (Id, Sel) callconv(.c) u16, ev, "keyCode", .{});
        const flags = flagsOf(ev);
        const m = mackeys.mods(flags, pressedButtons());
        const slot: ?*u32 = if (code < w.down_syms.len) &w.down_syms[code] else null;
        if (!pressed) {
            const sym = if (slot) |sl| sl.* else 0;
            if (slot) |sl| sl.* = 0;
            const s = if (sym != 0) sym else mackeys.special(code) orelse return;
            w.owner.push(.{ .key = .{ .window = &w.window, .keysym = s, .keycode = mackeys.tkKeycode(s, code), .pressed = false, .repeat = false, .mods = m, .time_ms = timeMs(ev) } });
            return;
        }
        const plain = textOf(objc.call(fn (Id, Sel) callconv(.c) ?Id, ev, "charactersIgnoringModifiers", .{}));
        const typed = textOf(objc.call(fn (Id, Sel) callconv(.c) ?Id, ev, "characters", .{}));
        var e: Event = .{ .key = .{ .window = &w.window, .keysym = 0, .keycode = code, .pressed = true, .repeat = objc.call(fn (Id, Sel) callconv(.c) bool, ev, "isARepeat", .{}), .mods = m, .time_ms = timeMs(ev) } };
        const r = mackeys.press(code, plain, typed, flags, &e.key.text) orelse return;
        e.key.keysym = r.sym;
        e.key.keycode = mackeys.tkKeycode(r.sym, code);
        e.key.text_len = r.len;
        if (slot) |sl| sl.* = r.sym;
        // A held key gives a release before each repeated press, as Tk
        // does on macOS (ztk#2300).
        if (mackeys.repeatRelease(e)) |up| w.owner.push(up);
        w.owner.push(e);
    }

    fn textOf(str: ?Id) []const u8 {
        return objc.utf8(str orelse return "");
    }

    /// A modifier key: a press when its flag is now set, else a release.
    fn flagsEvent(w: *Win, ev: Id) void {
        const code = objc.call(fn (Id, Sel) callconv(.c) u16, ev, "keyCode", .{});
        const sym = mackeys.modifierKey(code) orelse return;
        const flags = flagsOf(ev);
        const pressed = flags & mackeys.modifierFlag(code) != 0;
        // The state before the key, as X11 gives it: the flag of a press is not in it yet.
        const before = if (pressed) flags & ~mackeys.modifierFlag(code) else flags | mackeys.modifierFlag(code);
        w.owner.push(.{ .key = .{ .window = &w.window, .keysym = sym, .keycode = mackeys.tkKeycode(sym, code), .pressed = pressed, .repeat = false, .mods = mackeys.mods(before, pressedButtons()), .time_ms = timeMs(ev) } });
    }

    fn buttonEvent(w: *Win, ev: Id, pressed: bool) void {
        const number = objc.call(fn (Id, Sel) callconv(.c) isize, ev, "buttonNumber", .{});
        const b = mackeys.button(number) orelse return;
        const p = pointIn(w, ev);
        const x: f32 = @floatCast(p.x);
        const y: f32 = @floatCast(p.y);
        w.window.feedPointer(x, y);
        // The state before the event, as X11 gives it: a press is not in it yet.
        var buttons = pressedButtons();
        const bit: u64 = switch (number) {
            0 => 1,
            1 => 2,
            2 => 4,
            else => 0,
        };
        buttons = if (pressed) buttons & ~bit else buttons | bit;
        w.owner.push(.{ .button = .{ .window = &w.window, .button = b, .pressed = pressed, .x = x, .y = y, .mods = mackeys.mods(flagsOf(ev), buttons), .time_ms = timeMs(ev) } });
    }

    fn motionEvent(w: *Win, ev: Id) void {
        const p = pointIn(w, ev);
        const x: f32 = @floatCast(p.x);
        const y: f32 = @floatCast(p.y);
        w.window.feedPointer(x, y);
        w.owner.push(.{ .motion = .{ .window = &w.window, .x = x, .y = y, .mods = mackeys.mods(flagsOf(ev), pressedButtons()), .time_ms = timeMs(ev) } });
    }

    /// A trackpad, and a mouse with a smooth wheel such as the Magic Mouse,
    /// give precise deltas in points: the event has them as pixels, the
    /// logical pixels of ztk, so the content follows the fingers (#830).
    /// The deltas of the momentum after a fling come the same way. A mouse
    /// wheel gives lines, and a line is one step. AppKit gives a positive
    /// delta for a scroll toward the top, and the event a positive delta
    /// toward the bottom.
    fn scrollEvent(w: *Win, ev: Id) void {
        const precise = objc.call(fn (Id, Sel) callconv(.c) bool, ev, "hasPreciseScrollingDeltas", .{});
        const dx = objc.call(fn (Id, Sel) callconv(.c) f64, ev, "scrollingDeltaX", .{});
        const dy = objc.call(fn (Id, Sel) callconv(.c) f64, ev, "scrollingDeltaY", .{});
        const phase = scrollPhase(
            objc.call(fn (Id, Sel) callconv(.c) u64, ev, "phase", .{}),
            objc.call(fn (Id, Sel) callconv(.c) u64, ev, "momentumPhase", .{}),
        );
        // A touch, a lift, or the end of the momentum has no step, but
        // its phase ends or starts a gesture (ztk#1957).
        if (dx == 0 and dy == 0 and phase == .none) return;
        const p = pointIn(w, ev);
        w.owner.push(.{ .scroll = .{ .window = &w.window, .dx = @floatCast(-dx), .dy = @floatCast(-dy), .x = @floatCast(p.x), .y = @floatCast(p.y), .mods = mackeys.mods(flagsOf(ev), pressedButtons()), .time_ms = timeMs(ev), .pixels = precise, .phase = phase } });
    }

    /// A pinch of the trackpad (`magnifyWithEvent:`, ztk#2422). AppKit
    /// gives the change of each step as `magnification`, which a view
    /// applies as a factor of 1 + magnification: the scale since the
    /// start is their product. The phase of the gesture gives the start
    /// and the end.
    fn magnifyEvent(w: *Win, ev: Id) void {
        const bits = objc.call(fn (Id, Sel) callconv(.c) u64, ev, "phase", .{});
        const m = objc.call(fn (Id, Sel) callconv(.c) f64, ev, "magnification", .{});
        const phase: event.TouchPhase = if (bits & 1 != 0) .began else if (bits & 8 != 0) .ended else if (bits & 16 != 0) .cancelled else .moved;
        if (phase == .began) w.pinch_scale = 1;
        w.pinch_scale *= @floatCast(@max(1 + m, 0.01));
        const p = pointIn(w, ev);
        w.owner.push(.{ .pinch = .{ .window = &w.window, .phase = phase, .scale = w.pinch_scale, .x = @floatCast(p.x), .y = @floatCast(p.y), .mods = mackeys.mods(flagsOf(ev), pressedButtons()), .time_ms = timeMs(ev) } });
    }

    /// The phase of a scroll from the bits of `NSEventPhase`: began 1,
    /// stationary 2, changed 4, ended 8, cancelled 16, may begin 32. The
    /// momentum uses the same bits.
    fn scrollPhase(phase: u64, momentum: u64) event.ScrollPhase {
        if (momentum != 0) return if (momentum & (8 | 16) != 0) .momentum_ended else .momentum;
        if (phase & 32 != 0) return .may_begin;
        if (phase & 1 != 0) return .began;
        if (phase & (2 | 4) != 0) return .changed;
        if (phase & 8 != 0) return .ended;
        if (phase & 16 != 0) return .cancelled;
        return .none;
    }

    fn vSetCursor(_: *anyopaque, win: *Window, shape: plat.Cursor) void {
        const w = winOf(win);
        if (w.cursor == shape) return;
        w.cursor = shape;
        // The shape changes now when the pointer is over the view, and at
        // the next cursor update otherwise.
        const p = objc.call(fn (Id, Sel) callconv(.c) NSPoint, w.ns_window, "mouseLocationOutsideOfEventStream", .{});
        const v = objc.call(fn (Id, Sel, NSPoint, ?Id) callconv(.c) NSPoint, w.view, "convertPoint:fromView:", .{ p, null });
        const b = objc.callStruct(NSRect, w.view, "bounds");
        if (v.x >= 0 and v.y >= 0 and v.x < b.size.w and v.y < b.size.h) objc.send(nsCursor(shape), "set", .{});
    }

    /// The `NSCursor` of a shape. AppKit has no wait, progress, move, or
    /// help cursor, so those are the arrow. The diagonal resize shapes need
    /// macOS 15.
    fn nsCursor(shape: plat.Cursor) Id {
        const cls = objc.class("NSCursor").?;
        if (shape == .none) return blankCursor(cls);
        const name: [*:0]const u8 = switch (shape) {
            .pointer => "pointingHandCursor",
            .text => "IBeamCursor",
            .crosshair => "crosshairCursor",
            .not_allowed => "operationNotAllowedCursor",
            .grab => "openHandCursor",
            .grabbing, .move => "closedHandCursor",
            .ew_resize => "resizeLeftRightCursor",
            .ns_resize => "resizeUpDownCursor",
            .nwse_resize, .nesw_resize => return diagonal(cls, shape) orelse arrow(cls),
            else => "arrowCursor",
        };
        return objc.call(fn (Class, Sel) callconv(.c) Id, cls, name, .{});
    }

    /// The cursor `none`: an empty image of one point, made once.
    var blank: ?Id = null;
    fn blankCursor(cls: Class) Id {
        if (blank) |c| return c;
        const img_alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSImage").?, "alloc", .{});
        const img = objc.call(fn (Id, Sel, NSSize) callconv(.c) Id, img_alloc, "initWithSize:", .{NSSize{ .w = 1, .h = 1 }});
        const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, cls, "alloc", .{});
        const c = objc.call(fn (Id, Sel, Id, NSPoint) callconv(.c) Id, alloc, "initWithImage:hotSpot:", .{ img, NSPoint{ .x = 0, .y = 0 } });
        objc.release(img);
        blank = c;
        return c;
    }

    fn arrow(cls: Class) Id {
        return objc.call(fn (Class, Sel) callconv(.c) Id, cls, "arrowCursor", .{});
    }

    /// `frameResizeCursorFromPosition:inDirections:` of macOS 15. The
    /// position is a corner of `NSCursorFrameResizePosition`: top (1) with
    /// left (2) or right (8). The directions are inward and outward (3).
    fn diagonal(cls: Class, shape: plat.Cursor) ?Id {
        const s = objc.sel("frameResizeCursorFromPosition:inDirections:");
        const meta: Id = @ptrCast(cls);
        if (!objc.call(fn (Id, Sel, Sel) callconv(.c) bool, meta, "respondsToSelector:", .{s})) return null;
        const position: usize = if (shape == .nwse_resize) 1 | 2 else 1 | 8;
        return objc.call(fn (Class, Sel, usize, usize) callconv(.c) ?Id, cls, "frameResizeCursorFromPosition:inDirections:", .{ position, 3 });
    }

    // ---- The input method ----

    fn freeTexts(a: *AppKit, list: *std.ArrayListUnmanaged([]u8)) void {
        for (list.items) |x| a.gpa.free(x);
        list.clearRetainingCapacity();
    }

    fn keepText(a: *AppKit, text: []const u8) ?[]const u8 {
        const copy = a.gpa.dupe(u8, text) catch return null;
        a.texts_new.append(a.gpa, copy) catch {
            a.gpa.free(copy);
            return null;
        };
        return copy;
    }

    /// Gives the core the edits of the input method, and frees them.
    fn apply(w: *Win, out: *macime.Actions) void {
        const a = w.owner;
        defer {
            textdoc.Doc.freeActions(a.gpa, out.items);
            out.deinit(a.gpa);
        }
        for (out.items) |act| switch (act) {
            .preedit => |p| if (a.keepText(p.text)) |x| a.push(.{ .preedit = .{ .window = &w.window, .text = x, .caret = p.caret } }),
            .commit => |c| commitText(w, c),
            .delete => |n| a.push(.{ .delete_surrounding = .{ .window = &w.window, .before = n, .after = 0 } }),
            .move => |n| a.push(.{ .cursor_move = .{ .window = &w.window, .offset = n } }),
        };
    }

    fn commitText(w: *Win, text: []const u8) void {
        const a = w.owner;
        if (a.keepText(text)) |x| a.push(.{ .commit = .{ .window = &w.window, .text = x } });
    }

    /// A range of AppKit, or null for `NSNotFound`.
    fn rangeOf(r: NSRange) ?[2]usize {
        if (r.location >= not_found) return null;
        return .{ r.location, r.location +| r.length };
    }

    fn vTextContext(_: *anyopaque, win: *Window, before: []const u8, after: []const u8) void {
        winOf(win).ime.setContext(before, after);
    }

    fn vTextCaret(_: *anyopaque, win: *Window, rect: geom.Rect) void {
        const w = winOf(win);
        w.caret_rect = rect;
        if (w.ime_on) if (inputContext(w.view)) |ctx| objc.send(ctx, "invalidateCharacterCoordinates", .{});
    }

    fn vTextSelection(_: *anyopaque, win: *Window, text: []const u8, editable: bool) void {
        const w = winOf(win);
        w.sel_text.clearRetainingCapacity();
        w.sel_text.appendSlice(w.owner.gpa, text) catch w.sel_text.clearRetainingCapacity();
        w.sel_editable = editable;
    }

    /// True for the type of plain text: its name of now, or the old name
    /// `NSStringPboardType` that the Services still use.
    fn isStringType(typ: ?Id) bool {
        const t = typ orelse return false;
        if (objc.call(fn (Id, Sel, Id) callconv(.c) bool, t, "isEqualToString:", .{NSPasteboardTypeString})) return true;
        return objc.call(fn (Id, Sel, Id) callconv(.c) bool, t, "isEqualToString:", .{objc.tempString("NSStringPboardType")});
    }

    /// The view is the requestor of a service of text when it has the
    /// text that the service needs, and accepts the text that it gives.
    fn onValidRequestor(view: Id, _: Sel, send: ?Id, ret: ?Id) callconv(.c) ?Id {
        const w = dataOf(view) orelse return null;
        if (send == null and ret == null) return null;
        if (send != null and !(isStringType(send) and w.sel_text.items.len > 0)) return null;
        if (ret != null and !(isStringType(ret) and w.sel_editable)) return null;
        return view;
    }

    /// Puts the selected text on the pasteboard of a service.
    fn onWriteSelection(view: Id, _: Sel, board: Id, types: Id) callconv(.c) bool {
        const w = dataOf(view) orelse return false;
        if (w.sel_text.items.len == 0) return false;
        const n = objc.call(fn (Id, Sel) callconv(.c) usize, types, "count", .{});
        var i: usize = 0;
        while (i < n and !isStringType(objc.call(fn (Id, Sel, usize) callconv(.c) Id, types, "objectAtIndex:", .{i}))) i += 1;
        if (i == n) return false;
        _ = objc.call(fn (Id, Sel) callconv(.c) isize, board, "clearContents", .{});
        const s = objc.nsString(w.sel_text.items);
        defer objc.release(s);
        return objc.call(fn (Id, Sel, Id, Id) callconv(.c) bool, board, "setString:forType:", .{ s, NSPasteboardTypeString });
    }

    /// The text of a service, typed in place of the selection.
    fn onReadSelection(view: Id, _: Sel, board: Id) callconv(.c) bool {
        const w = dataOf(view) orelse return false;
        if (!w.sel_editable) return false;
        const s = objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, board, "stringForType:", .{NSPasteboardTypeString}) orelse return false;
        commitText(w, objc.utf8(s));
        return true;
    }

    // ---- Spell check (ztk#1075) ----

    fn vSpellCheck(ptr: *anyopaque, lang: []const u8, text: []const u8, out: *std.ArrayListUnmanaged(plat.SpellRange)) void {
        macspell.check(lang, text, out, self(ptr).gpa);
    }

    fn vSpellSuggest(_: *anyopaque, lang: []const u8, word: []const u8, gpa: std.mem.Allocator) [][]u8 {
        return macspell.suggest(lang, word, gpa);
    }

    fn vSpellCorrect(_: *anyopaque, lang: []const u8, word: []const u8, gpa: std.mem.Allocator) ?[]u8 {
        return macspell.correct(lang, word, gpa);
    }

    fn vSpellLearn(_: *anyopaque, _: []const u8, word: []const u8, add: bool) void {
        macspell.learn(word, add);
    }

    fn vTextInput(_: *anyopaque, win: *Window, on: bool, rect: geom.Rect) void {
        const w = winOf(win);
        w.ime_rect = rect;
        if (on == w.ime_on) {
            if (on) if (inputContext(w.view)) |ctx| objc.send(ctx, "invalidateCharacterCoordinates", .{});
            return;
        }
        w.ime_on = on;
        if (!on) {
            if (inputContext(w.view)) |ctx| objc.send(ctx, "discardMarkedText", .{});
            var out: macime.Actions = .empty;
            w.ime.discard(&out) catch {};
            apply(w, &out);
        }
    }

    fn inputContext(view: Id) ?Id {
        return objc.call(fn (Id, Sel) callconv(.c) ?Id, view, "inputContext", .{});
    }

    /// The text of an `NSString` or an `NSAttributedString`.
    fn plainString(obj: Id) Id {
        const attributed = objc.class("NSAttributedString").?;
        if (objc.call(fn (Id, Sel, Class) callconv(.c) bool, obj, "isKindOfClass:", .{attributed}))
            return objc.call(fn (Id, Sel) callconv(.c) Id, obj, "string", .{});
        return obj;
    }

    fn onHasMarked(view: Id, _: Sel) callconv(.c) bool {
        const w = dataOf(view) orelse return false;
        return w.ime.hasMarked();
    }

    fn onMarkedRange(view: Id, _: Sel) callconv(.c) NSRange {
        const w = dataOf(view) orelse return .{ .location = not_found, .length = 0 };
        const r = w.ime.markedRange() orelse return .{ .location = not_found, .length = 0 };
        return .{ .location = r[0], .length = r[1] };
    }

    /// The insert cursor in the text around it (`textContext`).
    fn onSelectedRange(view: Id, _: Sel) callconv(.c) NSRange {
        const w = dataOf(view) orelse return .{ .location = not_found, .length = 0 };
        const r = w.ime.selectedRange();
        return .{ .location = r[0], .length = r[1] };
    }

    fn onSetMarked(view: Id, _: Sel, text: Id, selected: NSRange, replace: NSRange) callconv(.c) void {
        const w = dataOf(view) orelse return;
        const str = plainString(text);
        var out: macime.Actions = .empty;
        w.ime.setMarked(&out, objc.utf8(str), selected.location, rangeOf(replace)) catch {};
        apply(w, &out);
    }

    fn onUnmark(view: Id, _: Sel) callconv(.c) void {
        const w = dataOf(view) orelse return;
        var out: macime.Actions = .empty;
        w.ime.unmark(&out) catch {};
        apply(w, &out);
    }

    fn onInsert(view: Id, _: Sel, text: Id, replace: NSRange) callconv(.c) void {
        const w = dataOf(view) orelse return;
        const str = plainString(text);
        var out: macime.Actions = .empty;
        w.ime.insert(&out, objc.utf8(str), rangeOf(replace)) catch {};
        apply(w, &out);
    }

    fn onCommand(view: Id, _: Sel, _: Sel) callconv(.c) void {
        if (dataOf(view)) |w| w.ime.command();
    }

    fn onValidAttributes(_: Id, _: Sel) callconv(.c) Id {
        return objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSArray").?, "array", .{});
    }

    /// The text of a range around the cursor, for the input method: the
    /// candidates of a word in context, and reconversion.
    fn onAttributedSubstring(view: Id, _: Sel, range: NSRange, actual: ?*NSRange) callconv(.c) ?Id {
        const w = dataOf(view) orelse return null;
        if (range.location >= not_found) return null;
        const gpa = w.owner.gpa;
        const sub = w.ime.substring(range.location, range.length) catch return null;
        defer gpa.free(sub.text);
        if (actual) |r| r.* = .{ .location = sub.start, .length = sub.text.len };
        const text = textdoc.utf8(gpa, sub.text) catch return null;
        defer gpa.free(text);
        const str = objc.nsString(text);
        defer objc.release(str);
        const cls = objc.class("NSAttributedString").?;
        const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, cls, "alloc", .{});
        const out = objc.call(fn (Id, Sel, Id) callconv(.c) Id, alloc, "initWithString:", .{str});
        return objc.call(fn (Id, Sel) callconv(.c) Id, out, "autorelease", .{});
    }

    fn onCharacterIndex(_: Id, _: Sel, _: NSPoint) callconv(.c) usize {
        return not_found;
    }

    /// The insert cursor of the widget in screen coordinates, so the
    /// candidate window of the input method opens below it, or the box of
    /// the widget when the cursor is out of view.
    fn onFirstRect(view: Id, _: Sel, range: NSRange, actual: ?*NSRange) callconv(.c) NSRect {
        if (actual) |r| r.* = range;
        const w = dataOf(view) orelse return .{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = 0, .h = 0 } };
        const r = if (w.caret_rect.h > 0) w.caret_rect else w.ime_rect;
        // The view is flipped: the bottom left of the box has the larger y.
        const bottom_left = NSPoint{ .x = @floatFromInt(r.x), .y = @floatFromInt(r.y + r.h) };
        const in_window = objc.call(fn (Id, Sel, NSPoint, ?Id) callconv(.c) NSPoint, view, "convertPoint:toView:", .{ bottom_left, null });
        const on_screen = objc.call(fn (Id, Sel, NSPoint) callconv(.c) NSPoint, w.ns_window, "convertPointToScreen:", .{in_window});
        return .{ .origin = on_screen, .size = .{ .w = @floatFromInt(r.w), .h = @floatFromInt(r.h) } };
    }

    // ---- The appearance ----

    fn notificationCenter() Id {
        return objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSNotificationCenter").?, "defaultCenter", .{});
    }

    fn observe(a: *AppKit) void {
        const cls = observerClass();
        const o = objc.new(cls);
        objc.setData(o, a);
        const key = objc.nsString("effectiveAppearance");
        defer objc.release(key);
        // Options 0 and a null context: the observer reads the new value itself.
        objc.call(fn (Id, Sel, Id, Id, usize, ?*anyopaque) callconv(.c) void, a.app, "addObserver:forKeyPath:options:context:", .{ o, key, 0, null });
        objc.call(fn (Id, Sel, Id, Sel, Id, ?Id) callconv(.c) void, notificationCenter(), "addObserver:selector:name:object:", .{ o, objc.sel("ztkColors:"), NSSystemColorsDidChangeNotification, null });
        // The setting "Show scroll bars", and a mouse that comes or goes.
        const scrollers = objc.nsString("NSPreferredScrollerStyleDidChangeNotification");
        defer objc.release(scrollers);
        objc.call(fn (Id, Sel, Id, Sel, Id, ?Id) callconv(.c) void, notificationCenter(), "addObserver:selector:name:object:", .{ o, objc.sel("ztkColors:"), scrollers, null });
        // A change of Reduce motion, Increase contrast, or Reduce
        // transparency in the settings of Accessibility is an `appearance`
        // event too: the core reads `appearance` and `reducedMotion` again.
        const ws = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSWorkspace").?, "sharedWorkspace", .{});
        const wsc = objc.call(fn (Id, Sel) callconv(.c) Id, ws, "notificationCenter", .{});
        const name = objc.nsString("NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification");
        defer objc.release(name);
        objc.call(fn (Id, Sel, Id, Sel, Id, ?Id) callconv(.c) void, wsc, "addObserver:selector:name:object:", .{ o, objc.sel("ztkColors:"), name, null });
        a.observer = o;
    }

    /// One `appearance` event for the program. The core reads the
    /// appearance again for each window, so the event names the first one.
    fn appearanceChanged(a: *AppKit) void {
        if (a.wins.items.len == 0) return;
        for (a.events.items) |e| if (e == .appearance) return;
        a.push(.{ .appearance = .{ .window = &a.wins.items[0].window } });
    }

    /// The setting Reduce motion of Accessibility.
    fn vReducedMotion(_: *anyopaque) bool {
        const ws = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSWorkspace").?, "sharedWorkspace", .{});
        return objc.call(fn (Id, Sel) callconv(.c) bool, ws, "accessibilityDisplayShouldReduceMotion", .{});
    }

    /// `wm attributes -fullscreen` and `-topmost`. Full screen is the full
    /// screen of macOS, a space of its own with an animation, which
    /// `toggleFullScreen:` starts only when the state differs. Topmost is
    /// the floating level of panels.
    /// `wm withdraw` takes the window off the screen, and `wm deiconify`
    /// puts it back in front, as the key window. A click of the Dock icon
    /// shows a withdrawn `.` again (ztk#1511).
    fn vSetVisible(_: *anyopaque, win: *Window, on: bool) void {
        const w = winOf(win);
        if (on) {
            objc.send(w.ns_window, "makeKeyAndOrderFront:", .{@as(?Id, null)});
        } else {
            objc.send(w.ns_window, "orderOut:", .{@as(?Id, null)});
        }
    }

    fn vSetWindowState(_: *anyopaque, win: *Window, st: plat.WindowState) void {
        const w = winOf(win);
        const full_mask: usize = 1 << 14; // NSWindowStyleMaskFullScreen
        const mask = objc.call(fn (Id, Sel) callconv(.c) usize, w.ns_window, "styleMask", .{});
        if ((mask & full_mask != 0) != st.fullscreen)
            objc.call(fn (Id, Sel, ?Id) callconv(.c) void, w.ns_window, "toggleFullScreen:", .{null})
        else if (!st.fullscreen and zoomed(w) != st.zoomed)
            objc.call(fn (Id, Sel, ?Id) callconv(.c) void, w.ns_window, "zoom:", .{null});
        // NSFloatingWindowLevel 3, NSNormalWindowLevel 0.
        objc.call(fn (Id, Sel, isize) callconv(.c) void, w.ns_window, "setLevel:", .{@as(isize, if (st.topmost) 3 else 0)});
    }

    // ---- The drops of other apps (ztk#62) ----

    const type_file_url = "public.file-url";
    const type_text = "public.utf8-plain-text";

    /// Registers the view for the pasteboard types of `types`, or for
    /// none, which stops the drops.
    fn vDropTypes(_: *anyopaque, win: *Window, types: plat.DropTypes) void {
        const w = winOf(win);
        w.drop_types = types;
        const pool = objc.Pool.push();
        defer pool.pop();
        objc.send(w.view, "unregisterDraggedTypes", .{});
        if (!types.any()) return;
        const arr = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
        if (types.files) objc.call(fn (Id, Sel, Id) callconv(.c) void, arr, "addObject:", .{objc.tempString(type_file_url)});
        if (types.text) objc.call(fn (Id, Sel, Id) callconv(.c) void, arr, "addObject:", .{objc.tempString(type_text)});
        objc.call(fn (Id, Sel, Id) callconv(.c) void, w.view, "registerForDraggedTypes:", .{arr});
    }

    /// The point of a drag in the view, in logical pixels from the top left.
    fn dragPoint(w: *Win, info: Id) NSPoint {
        const loc = objc.call(fn (Id, Sel) callconv(.c) NSPoint, info, "draggingLocation", .{});
        return objc.call(fn (Id, Sel, NSPoint, ?Id) callconv(.c) NSPoint, w.view, "convertPoint:fromView:", .{ loc, null });
    }

    /// True when the pasteboard of the drag has a kind that the window takes.
    fn dragWanted(w: *Win, info: Id) bool {
        const pb = objc.call(fn (Id, Sel) callconv(.c) Id, info, "draggingPasteboard", .{});
        const types = objc.call(fn (Id, Sel) callconv(.c) ?Id, pb, "types", .{}) orelse return false;
        const has = struct {
            fn of(list: Id, name: []const u8) bool {
                return objc.call(fn (Id, Sel, Id) callconv(.c) bool, list, "containsObject:", .{objc.tempString(name)});
            }
        };
        return (w.drop_types.files and has.of(types, type_file_url)) or (w.drop_types.text and has.of(types, type_text));
    }

    /// NSDragOperationCopy, or NSDragOperationNone.
    fn dragPhase(view: Id, info: Id, phase: event.DropPhase) usize {
        const w = dataOf(view) orelse return 0;
        const pool = objc.Pool.push();
        defer pool.pop();
        if (!dragWanted(w, info)) return 0;
        const p = dragPoint(w, info);
        w.owner.push(.{ .drop = .{ .window = &w.window, .phase = phase, .x = @floatCast(p.x), .y = @floatCast(p.y) } });
        return 1;
    }

    fn onDragEnter(view: Id, _: Sel, info: Id) callconv(.c) usize {
        return dragPhase(view, info, .enter);
    }

    fn onDragUpdate(view: Id, _: Sel, info: Id) callconv(.c) usize {
        return dragPhase(view, info, .over);
    }

    fn onDragExit(view: Id, _: Sel, _: ?Id) callconv(.c) void {
        const w = dataOf(view) orelse return;
        w.owner.push(.{ .drop = .{ .window = &w.window, .phase = .leave } });
    }

    fn onDragPrepare(view: Id, _: Sel, info: Id) callconv(.c) bool {
        const w = dataOf(view) orelse return false;
        return dragWanted(w, info);
    }

    /// The drop: the file URLs as host paths separated by 0, or the text.
    fn onDragPerform(view: Id, _: Sel, info: Id) callconv(.c) bool {
        const w = dataOf(view) orelse return false;
        const pool = objc.Pool.push();
        defer pool.pop();
        const a = w.owner;
        const pb = objc.call(fn (Id, Sel) callconv(.c) Id, info, "draggingPasteboard", .{});
        var files: std.ArrayList(u8) = .empty;
        defer files.deinit(a.gpa);
        if (w.drop_types.files) {
            const classes = [1]Id{@ptrCast(objc.class("NSURL").?)};
            const arr = objc.call(fn (Class, Sel, [*]const Id, usize) callconv(.c) Id, objc.class("NSArray").?, "arrayWithObjects:count:", .{ &classes, 1 });
            const yes_num = objc.call(fn (Class, Sel, bool) callconv(.c) Id, objc.class("NSNumber").?, "numberWithBool:", .{true});
            const keys = [1]Id{objc.tempString("NSPasteboardURLReadingFileURLsOnlyKey")};
            const vals = [1]Id{yes_num};
            const dict = objc.call(fn (Class, Sel, [*]const Id, [*]const Id, usize) callconv(.c) Id, objc.class("NSDictionary").?, "dictionaryWithObjects:forKeys:count:", .{ &vals, &keys, 1 });
            if (objc.call(fn (Id, Sel, Id, Id) callconv(.c) ?Id, pb, "readObjectsForClasses:options:", .{ arr, dict })) |urls| {
                const n = objc.call(fn (Id, Sel) callconv(.c) usize, urls, "count", .{});
                var i: usize = 0;
                while (i < n) : (i += 1) {
                    const url = objc.call(fn (Id, Sel, usize) callconv(.c) Id, urls, "objectAtIndex:", .{i});
                    const path = objc.call(fn (Id, Sel) callconv(.c) ?Id, url, "path", .{}) orelse continue;
                    if (files.items.len > 0) files.append(a.gpa, 0) catch return false;
                    files.appendSlice(a.gpa, objc.utf8(path)) catch return false;
                }
            }
        }
        var text: []const u8 = "";
        if (files.items.len == 0 and w.drop_types.text) {
            if (objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, pb, "stringForType:", .{objc.tempString(type_text)})) |str| text = objc.utf8(str);
        }
        if (files.items.len == 0 and text.len == 0) return false;
        const f = if (files.items.len > 0) a.keepText(files.items) orelse return false else "";
        const t = if (text.len > 0) a.keepText(text) orelse return false else "";
        const p = dragPoint(w, info);
        a.push(.{ .drop = .{ .window = &w.window, .phase = .drop, .x = @floatCast(p.x), .y = @floatCast(p.y), .files = f, .text = t } });
        return true;
    }

    fn vAppearance(ptr: *anyopaque) plat.Appearance {
        const a = self(ptr);
        const pool = objc.Pool.push();
        defer pool.pop();
        const appearance = objc.call(fn (Id, Sel) callconv(.c) ?Id, a.app, "effectiveAppearance", .{});
        var dark = false;
        if (appearance) |ap| {
            const pair = [2]Id{ NSAppearanceNameAqua, NSAppearanceNameDarkAqua };
            const list = objc.call(fn (Class, Sel, [*]const Id, usize) callconv(.c) Id, objc.class("NSArray").?, "arrayWithObjects:count:", .{ &pair, 2 });
            if (objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, ap, "bestMatchFromAppearancesWithNames:", .{list})) |best|
                dark = objc.call(fn (Id, Sel, Id) callconv(.c) bool, best, "isEqualToString:", .{NSAppearanceNameDarkAqua});
        }
        // NSScrollerStyleLegacy 0, NSScrollerStyleOverlay 1.
        const scroller = objc.call(fn (Class, Sel) callconv(.c) isize, objc.class("NSScroller").?, "preferredScrollerStyle", .{});
        const ws = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSWorkspace").?, "sharedWorkspace", .{});
        return .{
            .dark = dark,
            .accent = accentColor(appearance),
            .legacy_scrollbars = scroller == 0,
            .more_contrast = objc.call(fn (Id, Sel) callconv(.c) bool, ws, "accessibilityDisplayShouldIncreaseContrast", .{}),
            .less_transparency = objc.call(fn (Id, Sel) callconv(.c) bool, ws, "accessibilityDisplayShouldReduceTransparency", .{}),
            .reads = .{ .contrast = true, .transparency = true },
        };
    }

    /// `controlAccentColor` in sRGB. It is a dynamic color, so it resolves
    /// with the appearance of the program as the current drawing appearance.
    fn accentColor(appearance: ?Id) ?geom.Color {
        const cls = objc.class("NSAppearance").?;
        const saved = objc.call(fn (Class, Sel) callconv(.c) ?Id, cls, "currentAppearance", .{});
        if (appearance) |ap| objc.call(fn (Class, Sel, ?Id) callconv(.c) void, cls, "setCurrentAppearance:", .{ap});
        defer objc.call(fn (Class, Sel, ?Id) callconv(.c) void, cls, "setCurrentAppearance:", .{saved});
        const accent = objc.call(fn (Class, Sel) callconv(.c) ?Id, objc.class("NSColor").?, "controlAccentColor", .{}) orelse return null;
        const srgb = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSColorSpace").?, "sRGBColorSpace", .{});
        const c = objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, accent, "colorUsingColorSpace:", .{srgb}) orelse return null;
        var r: f64 = 0;
        var g: f64 = 0;
        var b: f64 = 0;
        var al: f64 = 0;
        objc.call(fn (Id, Sel, *f64, *f64, *f64, *f64) callconv(.c) void, c, "getRed:green:blue:alpha:", .{ &r, &g, &b, &al });
        return geom.Color.fromUnit(r, g, b);
    }

    fn onAppearance(obj: Id, _: Sel, _: ?Id, _: ?Id, _: ?Id, _: ?*anyopaque) callconv(.c) void {
        const a: *AppKit = @ptrCast(@alignCast(objc.getData(obj) orelse return));
        a.appearanceChanged();
    }

    fn onColors(obj: Id, _: Sel, _: ?Id) callconv(.c) void {
        const a: *AppKit = @ptrCast(@alignCast(objc.getData(obj) orelse return));
        a.appearanceChanged();
    }

    fn observerClass() Class {
        if (objc.class("ZtkAppearanceObserver")) |c| return c;
        const b = objc.ClassBuilder.begin("NSObject", "ZtkAppearanceObserver").?;
        // The key, the object, the change dictionary, and the context.
        b.method("observeValueForKeyPath:ofObject:change:context:", @ptrCast(&onAppearance), "v@:@@@^v");
        b.method("ztkColors:", @ptrCast(&onColors), "v@:@");
        return b.finish();
    }

    // ---- The classes made at run time ----

    fn winOf(win: *Window) *Win {
        return @ptrCast(@alignCast(win.impl.?));
    }

    fn dataOf(obj: Id) ?*Win {
        return @ptrCast(@alignCast(objc.getData(obj) orelse return null));
    }

    fn viewClass() Class {
        if (objc.class("ZtkView")) |c| return c;
        const b = objc.ClassBuilder.begin("NSView", "ZtkView").?;
        // "c@:": a BOOL result and no argument.
        b.method("isFlipped", @ptrCast(&yes), "c@:");
        b.method("accessibilityChildren", @ptrCast(&onAccessChildren), "@@:");
        b.method("acceptsFirstResponder", @ptrCast(&yes), "c@:");
        // A press in the title bar goes to the view; `barPress` moves the
        // window on the bar of `ztk::titlebar` outside its widgets.
        b.method("mouseDownCanMoveWindow", @ptrCast(&no), "c@:");
        b.method("ztkTick:", @ptrCast(&onTick), "v@:@");
        // "v@:@": no result and one object, the NSEvent.
        b.method("keyDown:", @ptrCast(&onKeyDown), "v@:@");
        b.method("keyUp:", @ptrCast(&onKeyUp), "v@:@");
        b.method("flagsChanged:", @ptrCast(&onFlags), "v@:@");
        for ([_][*:0]const u8{ "mouseDown:", "rightMouseDown:", "otherMouseDown:" }) |n| b.method(n, @ptrCast(&onDown), "v@:@");
        for ([_][*:0]const u8{ "mouseUp:", "rightMouseUp:", "otherMouseUp:" }) |n| b.method(n, @ptrCast(&onUp), "v@:@");
        for ([_][*:0]const u8{ "mouseMoved:", "mouseDragged:", "rightMouseDragged:", "otherMouseDragged:", "mouseEntered:" }) |n| b.method(n, @ptrCast(&onMotion), "v@:@");
        b.method("mouseExited:", @ptrCast(&onExit), "v@:@");
        b.method("scrollWheel:", @ptrCast(&onScroll), "v@:@");
        b.method("magnifyWithEvent:", @ptrCast(&onMagnify), "v@:@");
        b.method("cursorUpdate:", @ptrCast(&onCursorUpdate), "v@:@");
        // NSTextInputClient. "{_NSRange=QQ}" is an NSRange, and
        // "{CGRect={CGPoint=dd}{CGSize=dd}}" an NSRect.
        _ = b.protocol("NSTextInputClient");
        b.method("hasMarkedText", @ptrCast(&onHasMarked), "c@:");
        b.method("markedRange", @ptrCast(&onMarkedRange), "{_NSRange=QQ}@:");
        b.method("selectedRange", @ptrCast(&onSelectedRange), "{_NSRange=QQ}@:");
        b.method("setMarkedText:selectedRange:replacementRange:", @ptrCast(&onSetMarked), "v@:@{_NSRange=QQ}{_NSRange=QQ}");
        b.method("unmarkText", @ptrCast(&onUnmark), "v@:");
        b.method("insertText:replacementRange:", @ptrCast(&onInsert), "v@:@{_NSRange=QQ}");
        b.method("doCommandBySelector:", @ptrCast(&onCommand), "v@::");
        b.method("validAttributesForMarkedText", @ptrCast(&onValidAttributes), "@@:");
        b.method("attributedSubstringForProposedRange:actualRange:", @ptrCast(&onAttributedSubstring), "@@:{_NSRange=QQ}^{_NSRange=QQ}");
        b.method("characterIndexForPoint:", @ptrCast(&onCharacterIndex), "Q@:{CGPoint=dd}");
        b.method("firstRectForCharacterRange:actualRange:", @ptrCast(&onFirstRect), "{CGRect={CGPoint=dd}{CGSize=dd}}@:{_NSRange=QQ}^{_NSRange=QQ}");
        // The first click on a window that is not the key window also goes to the view.
        b.method("acceptsFirstMouse:", @ptrCast(&yesFor), "c@:@");
        b.method("validRequestorForSendType:returnType:", @ptrCast(&onValidRequestor), "@@:@@");
        b.method("writeSelectionToPasteboard:types:", @ptrCast(&onWriteSelection), "c@:@@");
        b.method("readSelectionFromPasteboard:", @ptrCast(&onReadSelection), "c@:@");
        // NSDraggingDestination: the drags of other apps (ztk#62).
        b.method("draggingEntered:", @ptrCast(&onDragEnter), "Q@:@");
        b.method("draggingUpdated:", @ptrCast(&onDragUpdate), "Q@:@");
        b.method("draggingExited:", @ptrCast(&onDragExit), "v@:@");
        b.method("prepareForDragOperation:", @ptrCast(&onDragPrepare), "c@:@");
        b.method("performDragOperation:", @ptrCast(&onDragPerform), "c@:@");
        return b.finish();
    }

    fn delegateClass() Class {
        if (objc.class("ZtkWindowDelegate")) |c| return c;
        const b = objc.ClassBuilder.begin("NSObject", "ZtkWindowDelegate").?;
        b.method("windowShouldClose:", @ptrCast(&onShouldClose), "c@:@");
        b.method("windowDidResize:", @ptrCast(&onResize), "v@:@");
        b.method("windowWillMove:", @ptrCast(&onUserPlace), "v@:@");
        b.method("windowWillStartLiveResize:", @ptrCast(&onLiveStart), "v@:@");
        b.method("windowDidEndLiveResize:", @ptrCast(&onLiveEnd), "v@:@");
        b.method("windowDidBecomeKey:", @ptrCast(&onBecomeKey), "v@:@");
        b.method("windowDidResignKey:", @ptrCast(&onResignKey), "v@:@");
        b.method("windowDidChangeBackingProperties:", @ptrCast(&onBacking), "v@:@");
        return b.finish();
    }

    fn yes(_: Id, _: Sel) callconv(.c) bool {
        return true;
    }

    fn no(_: Id, _: Sel) callconv(.c) bool {
        return false;
    }

    fn yesFor(_: Id, _: Sel, _: ?Id) callconv(.c) bool {
        return true;
    }

    fn onKeyDown(view: Id, _: Sel, ev: Id) callconv(.c) void {
        const w = dataOf(view) orelse return;
        // A key with Command or Control runs a binding and skips the input method.
        if (!w.ime_on or flagsOf(ev) & (mackeys.flag_command | mackeys.flag_control) != 0) return keyEvent(w, ev, true);
        w.ime.beginKey();
        const list = objc.call(fn (Class, Sel, Id) callconv(.c) Id, objc.class("NSArray").?, "arrayWithObject:", .{ev});
        objc.send(view, "interpretKeyEvents:", .{list});
        if (w.ime.endKey()) keyEvent(w, ev, true);
    }

    fn onKeyUp(view: Id, _: Sel, ev: Id) callconv(.c) void {
        if (dataOf(view)) |w| keyEvent(w, ev, false);
    }

    fn onFlags(view: Id, _: Sel, ev: Id) callconv(.c) void {
        if (dataOf(view)) |w| flagsEvent(w, ev);
    }

    fn onDown(view: Id, _: Sel, ev: Id) callconv(.c) void {
        const w = dataOf(view) orelse return;
        if (barPress(w, ev)) return;
        buttonEvent(w, ev, true);
    }

    fn onUp(view: Id, _: Sel, ev: Id) callconv(.c) void {
        if (dataOf(view)) |w| buttonEvent(w, ev, false);
    }

    fn onMotion(view: Id, _: Sel, ev: Id) callconv(.c) void {
        if (dataOf(view)) |w| motionEvent(w, ev);
    }

    fn onExit(view: Id, _: Sel, _: Id) callconv(.c) void {
        if (dataOf(view)) |w| w.owner.push(.{ .leave = .{ .window = &w.window } });
    }

    fn onScroll(view: Id, _: Sel, ev: Id) callconv(.c) void {
        if (dataOf(view)) |w| scrollEvent(w, ev);
    }

    fn onMagnify(view: Id, _: Sel, ev: Id) callconv(.c) void {
        if (dataOf(view)) |w| magnifyEvent(w, ev);
    }

    fn onCursorUpdate(view: Id, _: Sel, _: Id) callconv(.c) void {
        if (dataOf(view)) |w| objc.send(nsCursor(w.cursor), "set", .{});
    }

    fn onTick(view: Id, _: Sel, _: Id) callconv(.c) void {
        if (dataOf(view)) |w| tick(w);
        access.afterFrame(view);
    }

    fn onShouldClose(delegate: Id, _: Sel, _: Id) callconv(.c) bool {
        // The core decides: WM_DELETE_WINDOW, or destroyWindow.
        if (dataOf(delegate)) |w| w.owner.push(.{ .close = .{ .window = &w.window } });
        return false;
    }

    /// The user drags or resizes the window: from now on the window stays
    /// where the user puts it.
    fn onUserPlace(delegate: Id, _: Sel, _: Id) callconv(.c) void {
        const w = dataOf(delegate) orelse return;
        w.auto_center = false;
    }

    /// A drag of the edge starts: the window stays where the user puts
    /// it, and until the drag ends each frame shows in the Core Animation
    /// transaction of the new size, so no frame shows stretched or old.
    fn onLiveStart(delegate: Id, s: Sel, n: Id) callconv(.c) void {
        onUserPlace(delegate, s, n);
        const w = dataOf(delegate) orelse return;
        objc.send(w.layer, "setPresentsWithTransaction:", .{true});
    }

    fn onLiveEnd(delegate: Id, _: Sel, _: Id) callconv(.c) void {
        const w = dataOf(delegate) orelse return;
        objc.send(w.layer, "setPresentsWithTransaction:", .{false});
    }

    fn onResize(delegate: Id, _: Sel, _: Id) callconv(.c) void {
        const w = dataOf(delegate) orelse return;
        placeWindowButtons(w);
        const bounds = objc.callStruct(NSRect, w.view, "bounds");
        const size = geom.Size{ .w = @intFromFloat(@round(bounds.size.w)), .h = @intFromFloat(@round(bounds.size.h)) };
        if (size.w == w.window.size.w and size.h == w.window.size.h) return;
        w.window.size = size;
        // While the user drags the edge, AppKit runs its own loop and the
        // loop of ztk waits: the hook handles the resize and draws here, at
        // each new size, or the old image stays at the top left until the
        // mouse goes up. It queues no event: after the drag the loop would
        // handle the old sizes of the drag, and draw a frame at one of them.
        if (w.owner.live_resize) |hook| {
            if (objc.call(fn (Id, Sel) callconv(.c) bool, w.ns_window, "inLiveResize", .{})) {
                hook.call(hook.ctx, &w.window, size);
                return;
            }
        }
        w.owner.push(.{ .resize = .{ .window = &w.window, .size = size } });
    }

    fn onBecomeKey(delegate: Id, _: Sel, _: Id) callconv(.c) void {
        const w = dataOf(delegate) orelse return;
        w.owner.key_win = w;
        w.owner.menus.show(w.bar);
        w.owner.push(.{ .focus = .{ .window = &w.window, .focused = true } });
    }

    fn onResignKey(delegate: Id, _: Sel, _: Id) callconv(.c) void {
        if (dataOf(delegate)) |w| w.owner.push(.{ .focus = .{ .window = &w.window, .focused = false } });
    }

    fn onBacking(delegate: Id, _: Sel, _: Id) callconv(.c) void {
        const w = dataOf(delegate) orelse return;
        const scale: f32 = @floatCast(objc.call(fn (Id, Sel) callconv(.c) f64, w.ns_window, "backingScaleFactor", .{}));
        if (scale == w.window.scale) return;
        w.window.scale = scale;
        objc.send(w.layer, "setContentsScale:", .{@as(f64, scale)});
        w.owner.push(.{ .scale = .{ .window = &w.window, .scale = scale } });
    }
};

/// Sends a message with no result and at most one argument.
/// Gives a window the dark or the light appearance of AppKit, so its
/// title bar follows the scheme of the app (`--dark`, or a change of the
/// system while the app runs).
fn setDark(ns_window: Id, dark: bool) void {
    const name = if (dark) NSAppearanceNameDarkAqua else NSAppearanceNameAqua;
    const appearance = objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, objc.class("NSAppearance").?, "appearanceNamed:", .{name});
    objc.send(ns_window, "setAppearance:", .{appearance});
}

fn vSetWindowDark(_: *anyopaque, w: *Window, dark: bool) void {
    setDark(AppKit.winOf(w).ns_window, dark);
}
