//! The headless backend. It keeps windows, a clock, and an event queue
//! in memory. A test moves the clock and adds input with the control
//! functions. The pointer state (position and buttons) lives here, so
//! each event has the position and the button bits as X11 gives them.
//! The mods of an event have the buttons that were down before the event.
//! `poll` gives the queued events, and then one `frame` event for each
//! window that asked for a frame.
//!
//! The backend has popup surfaces and native menus for the tests. A popup
//! is a window with its `Popup` options in its record. The screen of a
//! popup is the toplevel window at the root of its chain, at 0,0. A popup
//! that ends past the screen on the side of its anchor flips to the other
//! side when it fits there, and then slides into the screen. The native menus
//! are off until a test sets `native_menus`. Then each menu call adds one
//! line of text to `menu_log`. `menuAction` calls the menu handler of the
//! core or queues a `menu` event, and `appCommand` queues an `app_command`.
//! With `fake_native`, the backend has the fake native views of
//! `headless_native.zig`, as a phone has native views.
//!
//! The clock of a test moves only in `wait`, by the full timeout, so a
//! timer is due at once. With `real_clock`, the clock is the monotonic
//! clock of the system, and `wait` sleeps. A program that shows a
//! headless window to a person, such as the preview of dockyard, uses
//! `real_clock`, so `after 1000` waits one second.
//!
//! The blink of a caret does not keep a headless run alive. A run ends
//! when only caret timers are left.
//!
//! With `real_clock`, a window gets at most one frame each `frame_us`,
//! as a display gives one at each refresh. A frame that is asked for
//! sooner waits in `wait` until its time, once `quick_frames` frames
//! came in a row with less time between them: a few frames of a change,
//! such as the map of a window, still come at once. A pass that does not wait,
//! such as `update`, takes it at once (`framesNow`), so the layout and
//! the draw of an update come as before. Without it, a transition or a
//! held finger drew thousands of frames in one second (ztk#2441).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const keysym = @import("../base/keysym.zig");
const plat = @import("platform.zig");
const host = @import("../sys/host.zig");
const wake_mod = @import("../sys/wake.zig");
const hostloop = @import("../sys/hostloop.zig");
const Wake = wake_mod.Wake;
const Event = event.Event;
const Mods = event.Mods;
const Window = plat.Window;
const Platform = plat.Platform;
const Frame = @import("../scene.zig").Frame;
const Target = @import("../render/thread.zig").Target;
const Atlas = @import("../text/atlas.zig").Atlas;
const cpu = @import("../render/cpu.zig");
const cpuframe = @import("../render/cpuframe.zig");
const Image = @import("../render/renderer.zig").Image;

/// What the render thread owns for one window: its copy of the atlas and the image.
const Surface = struct {
    host: *Headless,
    atlas: Atlas,
    image: ?Image = null,
    popup: bool = false,
    win: ?*const Window = null,
    /// The back image of `damage_only`, which owns `image` then.
    back: cpuframe.Back = .{},
};

/// A window of the backend. `min` is the least size of the last
/// `setMinSize`, for the tests; the backend does not enforce it.
const WinRec = struct { win: *Window, frame_wanted: bool = false, now: bool = false, last_frame_us: ?i64 = null, quick: u8 = 0, surface: *Surface, popup: ?plat.Popup = null, visible: bool = true, min: geom.Size = .{}, max: geom.Size = .{} };

/// A share sheet of `shareShow`.
pub const ShareRec = struct {
    text: []u8 = &.{},
    url: []u8 = &.{},
    file: []u8 = &.{},
    anchor: geom.Rect = .{},

    fn deinit(r: *ShareRec, gpa: std.mem.Allocator) void {
        gpa.free(r.text);
        gpa.free(r.url);
        gpa.free(r.file);
    }
};

pub const Headless = struct {
    gpa: std.mem.Allocator,
    now_us: i64 = 0,
    /// The time of `ztk::clock set`: the clock of the animations and of
    /// `ztk::clock get` stays there, and the timers go on with `now_us`.
    set_us: ?i64 = null,
    /// True: the clock is the clock of the system, and `wait` sleeps.
    real_clock: bool = false,
    /// A test says here that the clock runs, while it still sets the time:
    /// so two frames get the same microsecond (ztk#2588).
    clock_runs: ?bool = null,
    /// The time between two frames of a window with `real_clock`: 60 Hz.
    frame_us: i64 = 16_667,
    /// The window fills a screen of one size, as in the direct backend:
    /// a request of the App for a new size does nothing. The image of the
    /// Raspberry Pi (`pi.zig`) sets it.
    fixed_size: bool = false,
    /// The wake of another thread (#827): a wait with `real_clock` polls
    /// it in place of a sleep. Null on the systems that have none.
    wake: ?Wake = null,
    queue: std.ArrayListUnmanaged(Event) = .empty,
    windows: std.ArrayListUnmanaged(WinRec) = .empty,
    px: f32 = 0,
    py: f32 = 0,
    buttons: u8 = 0,
    mods: Mods = .{},
    /// Counts of calls, for the tests.
    frames_requested: u32 = 0,
    frames_drawn: u32 = 0,
    /// Draw only the damage of each frame into a back image that keeps
    /// the last frame (`render/cpuframe.zig`). The Pi with no OS sets it.
    damage_only: bool = false,
    /// The last draw with `damage_only`: its pixels, its redraw areas, and
    /// the quads of the scene.
    last_draw: struct { pixels: u64 = 0, areas: u32 = 0, quads: u32 = 0 } = .{},
    /// Counts the atlas patches that the draws applied, so a page knows when to upload the atlas again.
    patches_applied: u32 = 0,
    /// True: `draw` counts the frame and skips the CPU draw, for the benchmark.
    skip_draw: bool = false,
    /// True: a popup draws with the CPU also with `skip_draw`. The web page
    /// shows the image of a popup in a 2D canvas.
    draw_popups: bool = false,
    /// Milliseconds that a draw waits before it reads the surface. A test uses it
    /// to hold the render thread inside a draw.
    draw_delay_ms: u32 = 0,
    /// Counts the draws that started, for a test of a frame in flight.
    draws_started: std.atomic.Value(u32) = .init(0),
    /// The last pointer shape that the core set, and the count of the calls.
    cursor: ?plat.Cursor = null,
    cursor_calls: u32 = 0,
    /// The text of the last `clipboardSet`, and a text that a test puts on the
    /// clipboard in the place of another program. A set clears `clip_foreign`.
    clip_set: std.ArrayListUnmanaged(u8) = .empty,
    clip_foreign: ?[]const u8 = null,
    /// The last call of `textInput`, and the count of the calls.
    ime_on: bool = false,
    /// The last `ownKeyboard` of the core: the keyboard of ztk is on.
    own_keyboard: bool = false,
    ime_rect: geom.Rect = .{},
    ime_calls: u32 = 0,
    /// True: the table has `textContext`, as a phone backend with a soft
    /// keyboard. A test sets it before `platform`.
    soft_keyboard: bool = false,
    /// True: the table has `textSelection`, as the backend of macOS with
    /// its Services. A test sets it before `platform`.
    services: bool = false,
    /// True: the backend has a touch screen (`tk touchscreen`). A test sets it before `platform`.
    touch_screen: bool = false,
    /// False: a finger comes only as the pointer and button 1 (the web build).
    finger_events: bool = true,
    /// The frame that the core draws for each window (`decorations`), and
    /// the requests of that frame (`windowAction`), for the tests.
    decor: plat.Decorations = .{},
    /// The last area of `titlebarArea`: the height asked for, or -1 when
    /// the system has the bar, the boxes of its widgets, and the count of
    /// the calls. The bar of the system is 28 high, with `tb_left` at the
    /// left for the window buttons.
    tb_height: f32 = -1,
    /// The room of the window buttons at the left of the bar: 78, as on
    /// macOS, or 0 for a window with no buttons, as a page of the web.
    tb_left: f32 = 78,
    tb_holes: std.ArrayListUnmanaged(geom.Rect) = .empty,
    tb_calls: u32 = 0,
    actions: std.ArrayListUnmanaged(plat.WindowAction) = .empty,
    /// The last dark mode of a window from `setWindowDark`, or null.
    window_dark: ?bool = null,
    /// The last orientation of `setOrientation`.
    orientation: plat.Orientation = .any,
    /// The factor of the last `setZoom`.
    zoom: f32 = 1,
    /// The host of `setZoom` in the web build. The page gives the size and
    /// the scale of the window at a zoom of 1, so `web.zig` sets the size
    /// and the scale of a zoom. Null: the rule of `vSetZoom`.
    zoom_host: ?*const fn (w: *Window, factor: f32) void = null,
    /// The last call of `textContext`, and the count of the calls.
    ctx_before: std.ArrayListUnmanaged(u8) = .empty,
    ctx_after: std.ArrayListUnmanaged(u8) = .empty,
    ctx_calls: u32 = 0,
    /// The last rectangle of `textCaret`, and the count of the calls.
    caret: geom.Rect = .{},
    caret_calls: u32 = 0,
    /// The last call of `textSelection`, and the count of the calls.
    sel_text: std.ArrayListUnmanaged(u8) = .empty,
    sel_editable: bool = false,
    sel_calls: u32 = 0,
    /// The appearance of the system that a test sets. Null: light, with no accent.
    system: ?plat.Appearance = null,
    /// The colors of the system by index of GetSysColor that a test sets
    /// (ztk#2521). Null: the backend reads none.
    system_colors: [25]?geom.Color = @splat(null),
    /// The trays: the last call of `traySet` for each, and the count of the ids.
    trays: std.ArrayListUnmanaged(TrayRec) = .empty,
    /// The recent documents: the paths of `recentAdd` since the last
    /// `recentClear`, and the count of the clears.
    recent: std.ArrayListUnmanaged([]u8) = .empty,
    recent_clears: u32 = 0,
    /// The share sheets of `shareShow`: the items, with copies of the
    /// strings, and the anchor. `shareAnswer` ends the last one.
    shares: std.ArrayListUnmanaged(ShareRec) = .empty,
    /// The share sheet of a host that has one (the web page): each
    /// `shareShow` goes to it, in place of `shares`. Set it before
    /// `platform`: on the web, the backend has a share sheet only with it.
    share_host: ?*const fn (items: plat.ShareItems) plat.ShareResult = null,
    tray_next: u32 = 1,
    /// The last `setIcon`: the widths of its images, its window, and
    /// whether it was the default.
    icon_widths: [4]u32 = @splat(0),
    icon_count: usize = 0,
    icon_window: ?*Window = null,
    icon_default: bool = false,
    /// The kinds of drops of the last `dropTypes`.
    drop_types: plat.DropTypes = .{},
    /// The function of `setDropTest`, for the tests.
    drop_test: ?plat.DropTest = null,
    /// The native look and the text engine that the platform gives, for
    /// a test of a native look. Null: the modern look and the fonts of ztk.
    native_look: ?[]const u8 = null,
    /// The fine scroll steps carry the momentum of the system: the web
    /// build sets it, since a browser gives the momentum of a touchpad
    /// in its wheel events.
    system_momentum: bool = false,
    text_system: ?@import("../text/system.zig").System = null,
    /// The file dialog: the paths that the next dialog gives (null: a cancel),
    /// the filter that it gives, and the options of the last call.
    dialog_answer: ?[]const []const u8 = null,
    /// The file dialogs of a host that has its own (the web page): each
    /// `fileDialog` goes to it, in place of `dialog_answer`.
    dialog_host: ?*const fn (gpa: std.mem.Allocator, opts: *const plat.FileDialog) ?plat.FileDialogResult = null,
    /// The setting of the system for less motion that `reducedMotion` gives.
    reduced_motion: bool = false,
    dialog_filter: ?u32 = null,
    dialog_kind: ?plat.FileDialog.Kind = null,
    dialog_title: std.ArrayListUnmanaged(u8) = .empty,
    dialog_filters: usize = 0,
    dialog_multiple: bool = false,
    dialog_ext: [16]u8 = @splat(0),
    /// The last state of `taskbarSet`, and the count and the last kind of
    /// `attention`.
    taskbar: plat.Taskbar = .{},
    /// False: `ztk::has taskbar` gives 0. The web build sets it from the
    /// page: a browser with no app badge has no taskbar.
    taskbar_ready: bool = true,
    attentions: u32 = 0,
    attention_critical: bool = false,
    /// The shortcuts of `hotkeyAdd` that stay registered, and the next id.
    /// A sequence in `hotkey_taken` gets 0, as one that another app has.
    hotkeys: std.ArrayListUnmanaged(HotkeyRec) = .empty,
    hotkey_next: u32 = 1,
    hotkey_taken: ?u32 = null,
    /// The texts of the input method events in the queue, freed at the next `poll`.
    ime_texts: std.ArrayListUnmanaged([]u8) = .empty,
    ime_texts_old: std.ArrayListUnmanaged([]u8) = .empty,
    /// True: the platform of the backend has native menus. A test sets it before `platform`.
    native_menus: bool = false,
    /// True: the platform of the backend has popup surfaces. The web build
    /// clears it before `platform`, because its page draws one canvas.
    popups: bool = true,
    /// The fake file dialog of the platform (`dialog_answer`). Without
    /// it the file dialogs are those that ztk draws, as Tk has them on
    /// X11, so a script or a test can press their buttons.
    file_dialogs: bool = true,
    /// The screen of the popups in the coordinates of the window of ".".
    /// Null: that window. The web build sets the viewport of the page.
    screen: ?geom.Rect = null,
    /// True: the list of a combobox and a tooltip go in popups (`Platform.popovers`).
    popovers: bool = false,
    /// The main window of the web build. With `skip_draw`, each other
    /// toplevel draws with the CPU, because the page shows its image in a
    /// canvas of its own (a layer). Null: each window skips.
    layer_main: ?*Window = null,
    /// One line for each menu call, for example "set 3 [command Open Ctrl+O]".
    menu_log: std.ArrayListUnmanaged(u8) = .empty,
    /// The handler of the core for `opening` and `select`, from `setMenuHandler`.
    menu_handler: ?plat.MenuHandler = null,
    /// The namespace of the fake native views, `ios` or `android`. A test
    /// sets it before `platform`. Null: no native views, as on a desktop.
    fake_native: ?[]const u8 = null,
    /// The fake native views, after `platform` with `fake_native`.
    native: ?*@import("headless_native.zig").Fake = null,

    pub fn init(gpa: std.mem.Allocator) !*Headless {
        const h = try gpa.create(Headless);
        h.* = .{ .gpa = gpa, .wake = Wake.init() };
        return h;
    }

    pub fn platform(h: *Headless) Platform {
        if (h.fake_native) |ns| if (h.native == null) {
            const f = h.gpa.create(@import("headless_native.zig").Fake) catch @panic("out of memory for the fake native views");
            f.* = .{ .gpa = h.gpa, .ns = ns };
            h.native = f;
        };
        const vt = if (h.fake_native != null) &vtable_native else if (h.soft_keyboard) &vtable_soft else if (h.services) &vtable_services else if (web and h.share_host != null) &vtable_web_share else &vtable;
        return .{ .ptr = h, .vtable = vt, .thread_safe_draw = true, .native_menus = h.native_menus, .popups = h.popups, .popovers = h.popovers, .touch = h.touch_screen, .finger_events = h.finger_events, .fake_native = h.fake_native orelse "", .file_dialogs = if (h.file_dialogs) .{} else .{ .open = false, .save = false, .folder = false } };
    }

    /// The table of a page with a share sheet (`navigator.share`).
    const vtable_web_share: Platform.VTable = blk: {
        var v = vtable;
        v.shareShow = vShareShow;
        break :blk v;
    };

    /// The table of a phone backend with the fake native views and a soft keyboard.
    const vtable_native: Platform.VTable = blk: {
        var v = vtable_soft;
        v.native = vNative;
        v.nativeQuery = vNativeQuery;
        break :blk v;
    };

    fn vNative(ptr: *anyopaque, gpa: std.mem.Allocator, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
        const h = self(ptr);
        const f = h.native.?;
        const ok = f.request(gpa, args, out);
        for (f.events.items) |e| h.push(e);
        f.events.clearRetainingCapacity();
        return ok;
    }

    fn vNativeQuery(ptr: *anyopaque, q: plat.NativeQuery) void {
        self(ptr).native.?.query = q;
    }

    /// The table of a phone backend: `textContext` for a soft keyboard.
    const vtable_soft: Platform.VTable = blk: {
        var v = vtable;
        v.textContext = vTextContext;
        v.textCaret = vTextCaret;
        break :blk v;
    };

    /// The table of the backend of macOS: `textSelection` for the Services.
    const vtable_services: Platform.VTable = blk: {
        var v = vtable;
        v.textSelection = vTextSelection;
        break :blk v;
    };

    fn vTextSelection(ptr: *anyopaque, _: *Window, text: []const u8, editable: bool) void {
        const h = self(ptr);
        h.sel_text.clearRetainingCapacity();
        h.sel_text.appendSlice(h.gpa, text) catch {};
        h.sel_editable = editable;
        h.sel_calls += 1;
    }

    fn vTextContext(ptr: *anyopaque, _: *Window, before: []const u8, after: []const u8) void {
        const h = self(ptr);
        h.ctx_before.clearRetainingCapacity();
        h.ctx_before.appendSlice(h.gpa, before) catch {};
        h.ctx_after.clearRetainingCapacity();
        h.ctx_after.appendSlice(h.gpa, after) catch {};
        h.ctx_calls += 1;
    }

    fn vTextCaret(ptr: *anyopaque, _: *Window, rect: geom.Rect) void {
        const h = self(ptr);
        h.caret = rect;
        h.caret_calls += 1;
    }

    pub fn deinit(h: *Headless) void {
        h.tb_holes.deinit(h.gpa);
        if (h.wake) |w| w.deinit();
        for (h.windows.items) |r| {
            freeSurface(h, r.surface);
            h.gpa.destroy(r.win);
        }
        h.windows.deinit(h.gpa);
        h.queue.deinit(h.gpa);
        h.ctx_before.deinit(h.gpa);
        h.sel_text.deinit(h.gpa);
        h.ctx_after.deinit(h.gpa);
        h.clip_set.deinit(h.gpa);
        for (h.trays.items) |*r| r.tooltip.deinit(h.gpa);
        h.trays.deinit(h.gpa);
        h.dialog_title.deinit(h.gpa);
        for (h.recent.items) |p| h.gpa.free(p);
        h.recent.deinit(h.gpa);
        for (h.shares.items) |*r| r.deinit(h.gpa);
        h.shares.deinit(h.gpa);
        h.hotkeys.deinit(h.gpa);
        h.freeTexts(&h.ime_texts);
        h.freeTexts(&h.ime_texts_old);
        h.ime_texts.deinit(h.gpa);
        h.ime_texts_old.deinit(h.gpa);
        h.menu_log.deinit(h.gpa);
        h.actions.deinit(h.gpa);
        if (h.native) |f| {
            f.deinit();
            h.gpa.destroy(f);
        }
        h.gpa.destroy(h);
    }

    /// The web build: a browser has no tray and no global shortcut, so the
    /// fakes of the tests are not in it (ztk#845).
    const web = @import("builtin").cpu.arch.isWasm();

    const vtable: Platform.VTable = .{
        .titlebarArea = vTitlebarArea,
        .name = if (@import("builtin").cpu.arch.isWasm()) "web" else "headless",
        .deinit = vDeinit,
        .createWindow = vCreateWindow,
        .destroyWindow = vDestroyWindow,
        .setTitle = vSetTitle,
        .setVisible = vSetVisible,
        .requestSize = vRequestSize,
        .popupArea = vPopupArea,
        .setMinSize = vSetMinSize,
        .setMaxSize = vSetMaxSize,
        .requestFrame = vRequestFrame,
        .framesNow = vFramesNow,
        .wait = vWait,
        .wake = if (wake_mod.waitable) vWake else null,
        .poll = vPoll,
        .nowUs = vNowUs,
        .target = vTarget,
        .external_images = true,
        .setTimeUs = vSetTime,
        .clockRuns = vClockRuns,
        .timerUs = vTimerUs,
        .setCursor = vSetCursor,
        .clipboardSet = vClipboardSet,
        .clipboardGet = vClipboardGet,
        .textInput = vTextInput,
        .ownKeyboard = vOwnKeyboard,
        // A page moves its hidden text area to the caret, so the window of
        // an input method of the browser opens there (`ztk_caret`).
        .textCaret = if (web) vTextCaret else null,
        .setOrientation = vSetOrientation,
        .setWindowDark = vSetWindowDark,
        .decorations = vDecorations,
        .windowAction = vWindowAction,
        .setZoom = vSetZoom,
        .appearance = vAppearance,
        .systemColor = vSystemColor,
        .reducedMotion = vReducedMotion,
        .fileDialog = vFileDialog,
        .menuSet = vMenuSet,
        .menuEntrySet = vMenuEntrySet,
        .menuDrop = vMenuDrop,
        .setMenuBar = vSetMenuBar,
        .postMenu = vPostMenu,
        .unpostMenu = vUnpostMenu,
        .setMenuHandler = vSetMenuHandler,
        .trayCreate = if (web) null else vTrayCreate,
        .traySet = if (web) null else vTraySet,
        .trayDrop = if (web) null else vTrayDrop,
        .nativeLook = vNativeLook,
        .systemMomentum = vSystemMomentum,
        .textSystem = vTextSystem,
        .taskbarSet = vTaskbarSet,
        .taskbarReady = vTaskbarReady,
        .attention = vAttention,
        .recentAdd = vRecentAdd,
        .recentClear = vRecentClear,
        // The page has no share sheet yet (navigator.share).
        .shareShow = if (web) null else vShareShow,
        .hotkeyAdd = if (web) null else vHotkeyAdd,
        .hotkeyRemove = if (web) null else vHotkeyRemove,
        .dropTypes = vDropTypes,
        .setDropTest = vSetDropTest,
        .setIcon = vSetIcon,
    };

    fn vSetIcon(ptr: *anyopaque, w: *Window, icons: []const plat.TrayIcon, default: bool) void {
        const h = self(ptr);
        h.icon_count = icons.len;
        for (icons[0..@min(icons.len, h.icon_widths.len)], 0..) |icon, i| h.icon_widths[i] = icon.width;
        h.icon_window = w;
        h.icon_default = default;
    }

    pub const TrayRec = struct { id: plat.TrayId, width: u32 = 0, template: bool = false, tooltip: std.ArrayListUnmanaged(u8) = .empty, menu: plat.MenuId = 0 };

    fn vTrayCreate(ptr: *anyopaque, _: *Window, icon: plat.TrayIcon, template: bool, _: []const u8) plat.TrayId {
        const h = self(ptr);
        const id = h.tray_next;
        h.trays.append(h.gpa, .{ .id = id, .width = icon.width, .template = template }) catch return 0;
        h.tray_next += 1;
        return id;
    }

    fn vTraySet(ptr: *anyopaque, id: plat.TrayId, icon: plat.TrayIcon, template: bool, tooltip: []const u8, m: plat.MenuId) void {
        const h = self(ptr);
        const r = h.tray(id) orelse return;
        r.width = icon.width;
        r.template = template;
        r.menu = m;
        r.tooltip.clearRetainingCapacity();
        r.tooltip.appendSlice(h.gpa, tooltip) catch {};
    }

    fn vTrayDrop(ptr: *anyopaque, id: plat.TrayId) void {
        const h = self(ptr);
        for (h.trays.items, 0..) |*r, i| if (r.id == id) {
            r.tooltip.deinit(h.gpa);
            _ = h.trays.orderedRemove(i);
            return;
        };
    }

    /// The record of a tray, or null after its drop.
    fn vTaskbarReady(ptr: *anyopaque) bool {
        return self(ptr).taskbar_ready;
    }

    fn vTaskbarSet(ptr: *anyopaque, _: *Window, state: plat.Taskbar) void {
        self(ptr).taskbar = state;
    }

    fn vAttention(ptr: *anyopaque, _: *Window, critical: bool) void {
        const h = self(ptr);
        h.attentions += 1;
        h.attention_critical = critical;
    }

    fn vRecentAdd(ptr: *anyopaque, path: []const u8) bool {
        const h = self(ptr);
        const copy = h.gpa.dupe(u8, path) catch return false;
        h.recent.append(h.gpa, copy) catch {
            h.gpa.free(copy);
            return false;
        };
        return true;
    }

    fn vRecentClear(ptr: *anyopaque) void {
        const h = self(ptr);
        for (h.recent.items) |p| h.gpa.free(p);
        h.recent.clearRetainingCapacity();
        h.recent_clears += 1;
    }

    pub fn tray(h: *Headless, id: plat.TrayId) ?*TrayRec {
        for (h.trays.items) |*r| if (r.id == id) return r;
        return null;
    }

    /// Queues an action of the user on a tray.
    pub fn trayAction(h: *Headless, w: *Window, id: plat.TrayId, action: event.TrayAction) void {
        h.push(.{ .tray = .{ .window = w, .id = id, .action = action } });
    }

    pub const HotkeyRec = struct { id: plat.HotkeyId, window: *Window, mods: event.Mods, keysym: u32 };

    fn vHotkeyAdd(ptr: *anyopaque, w: *Window, mods: event.Mods, sym: u32) plat.HotkeyId {
        const h = self(ptr);
        if (h.hotkey_taken == sym) return 0;
        const id = h.hotkey_next;
        h.hotkeys.append(h.gpa, .{ .id = id, .window = w, .mods = mods, .keysym = sym }) catch return 0;
        h.hotkey_next += 1;
        return id;
    }

    fn vHotkeyRemove(ptr: *anyopaque, id: plat.HotkeyId) void {
        const h = self(ptr);
        for (h.hotkeys.items, 0..) |r, i| if (r.id == id) {
            _ = h.hotkeys.orderedRemove(i);
            return;
        };
    }

    /// Queues a press of a registered shortcut.
    pub fn hotkeyPress(h: *Headless, id: plat.HotkeyId) void {
        for (h.hotkeys.items) |r| if (r.id == id) h.push(.{ .hotkey = .{ .window = r.window, .id = id } });
    }

    fn vDropTypes(ptr: *anyopaque, _: *Window, types: plat.DropTypes) void {
        self(ptr).drop_types = types;
    }

    fn vSetDropTest(ptr: *anyopaque, hook: plat.DropTest) void {
        self(ptr).drop_test = hook;
    }

    /// Queues a phase of a drag of another app. The strings must live
    /// until the next poll.
    pub fn dragAt(h: *Headless, w: *Window, phase: event.DropPhase, x: f32, y: f32, files: []const u8, text: []const u8) void {
        h.push(.{ .drop = .{ .window = w, .phase = phase, .x = x, .y = y, .files = files, .text = text } });
    }

    fn vSetMenuHandler(ptr: *anyopaque, mh: plat.MenuHandler) void {
        self(ptr).menu_handler = mh;
    }

    fn logf(h: *Headless, comptime fmt: []const u8, args: anytype) void {
        h.menu_log.print(h.gpa, fmt, args) catch {};
    }

    fn logEntry(h: *Headless, e: *const plat.MenuEntry) void {
        h.logf(" [{s}", .{@tagName(e.kind)});
        if (e.label.len > 0) h.logf(" {s}", .{e.label});
        if (e.accelerator.len > 0) h.logf(" {s}", .{e.accelerator});
        if (e.underline >= 0) h.logf(" u{d}", .{e.underline});
        if (!e.enabled) h.logf(" disabled", .{});
        if (e.selected) h.logf(" on", .{});
        if (e.submenu != 0) h.logf(" ->{d}", .{e.submenu});
        if (e.column_break) h.logf(" break", .{});
        h.logf("]", .{});
    }

    fn vMenuSet(ptr: *anyopaque, m: *const plat.Menu) void {
        const h = self(ptr);
        h.logf("set {d}", .{m.id});
        if (m.title.len > 0) h.logf(" \"{s}\"", .{m.title});
        if (m.role != .none) h.logf(" role={s}", .{@tagName(m.role)});
        for (m.entries) |*e| h.logEntry(e);
        h.logf("\n", .{});
    }

    fn vMenuEntrySet(ptr: *anyopaque, id: plat.MenuId, index: u32, e: *const plat.MenuEntry) void {
        const h = self(ptr);
        h.logf("entry {d} {d}", .{ id, index });
        h.logEntry(e);
        h.logf("\n", .{});
    }

    fn vMenuDrop(ptr: *anyopaque, id: plat.MenuId) void {
        self(ptr).logf("drop {d}\n", .{id});
    }

    fn vSetMenuBar(ptr: *anyopaque, w: *Window, id: plat.MenuId) void {
        const h = self(ptr);
        h.logf("bar {d} {d}\n", .{ h.indexOf(w), id });
    }

    fn vPostMenu(ptr: *anyopaque, w: *Window, id: plat.MenuId, at: geom.Point, entry: i32) void {
        const h = self(ptr);
        h.logf("post {d} {d} {d} {d} {d}\n", .{ h.indexOf(w), id, at.x, at.y, entry });
    }

    fn vUnpostMenu(ptr: *anyopaque, id: plat.MenuId) void {
        self(ptr).logf("unpost {d}\n", .{id});
    }

    /// The index of a window in the list of windows, or -1.
    fn indexOf(h: *Headless, w: *Window) i64 {
        for (h.windows.items, 0..) |r, k| if (r.win == w) return @intCast(k);
        return -1;
    }

    fn vShareShow(ptr: *anyopaque, _: ?*Window, anchor: geom.Rect, items: plat.ShareItems) plat.ShareResult {
        const h = self(ptr);
        if (h.share_host) |f| return f(items);
        var r: ShareRec = .{ .anchor = anchor };
        if (dupeShare(h.gpa, &r, items)) |_| {
            h.shares.append(h.gpa, r) catch {
                r.deinit(h.gpa);
                return .failed;
            };
            return .ok;
        } else |_| {
            r.deinit(h.gpa);
            return .failed;
        }
    }

    fn dupeShare(gpa: std.mem.Allocator, r: *ShareRec, items: plat.ShareItems) !void {
        r.text = try gpa.dupe(u8, items.text);
        r.url = try gpa.dupe(u8, items.url);
        r.file = try gpa.dupe(u8, items.file);
    }

    /// Queues the end of the share sheet, as a tap of the user.
    pub fn shareAnswer(h: *Headless, status: event.ShareStatus, service: []const u8) void {
        h.queue.append(h.gpa, .{ .shared = .{ .status = status, .service = service } }) catch {};
    }

    /// Queues a command of the application menu with no window.
    pub fn appCommand(h: *Headless, cmd: event.AppCommand) void {
        h.queue.append(h.gpa, .{ .app_command = .{ .command = cmd } }) catch {};
    }

    /// The place of a window in the coordinates of the toplevel window at
    /// the root of its popup chain.
    pub fn absPos(h: *Headless, w: *const Window) geom.Point {
        for (h.windows.items) |r| if (r.win == w) {
            const p = r.popup orelse return .{};
            const o = h.absPos(p.parent);
            return .{ .x = o.x + w.pos.x, .y = o.y + w.pos.y };
        };
        return .{};
    }

    /// The screen of a popup chain in the coordinates of its root window:
    /// `screen`, or else the root window.
    fn screenOf(h: *Headless, w: *const Window) geom.Rect {
        for (h.windows.items) |r| if (r.win == w) {
            const p = r.popup orelse break;
            return h.screenOf(p.parent);
        };
        // A toplevel of the web build has its place in the window of "." in `pos`.
        if (h.screen) |s| return .{ .x = s.x - w.pos.x, .y = s.y - w.pos.y, .w = s.w, .h = s.h };
        return .{ .w = w.size.w, .h = w.size.h };
    }

    fn vPopupArea(ptr: *anyopaque, w: *Window, _: geom.Point) ?geom.Rect {
        const h: *Headless = @ptrCast(@alignCast(ptr));
        const base = h.absPos(w);
        const s = h.screenOf(w);
        return .{ .x = s.x - base.x, .y = s.y - base.y, .w = s.w, .h = s.h };
    }

    /// The place of a new popup in its parent: at its anchor, flipped
    /// and slid into the screen.
    fn place(h: *Headless, p: plat.Popup, surface: geom.Size) geom.Point {
        const mg = p.margin;
        const size: geom.Size = .{ .w = surface.w - mg.left - mg.right, .h = surface.h - mg.top - mg.bottom };
        const a = p.anchor;
        const o = p.offset;
        var x: i32 = undefined;
        var y: i32 = undefined;
        switch (p.side) {
            .below => {
                x = a.x + o.x;
                y = a.y + a.h + o.y;
            },
            .above => {
                x = a.x + o.x;
                y = a.y - size.h + o.y;
            },
            .right => {
                x = a.x + a.w + o.x;
                y = a.y + o.y;
            },
            .left => {
                x = a.x - size.w + o.x;
                y = a.y + o.y;
            },
        }
        const base = h.absPos(p.parent);
        const scr = h.screenOf(p.parent);
        const x0 = scr.x;
        const y0 = scr.y;
        const x1 = scr.x + scr.w;
        const y1 = scr.y + scr.h;
        // The flip mirrors the gap between the popup and the anchor.
        switch (p.side) {
            .below => if (base.y + y + size.h > y1) {
                const fy = a.y - (y - (a.y + a.h)) - size.h;
                if (base.y + fy >= y0) y = fy;
            },
            .above => if (base.y + y < y0) {
                const fy = a.y + a.h + (a.y - (y + size.h));
                if (base.y + fy + size.h <= y1) y = fy;
            },
            .right => if (base.x + x + size.w > x1) {
                const fx = a.x - (x - (a.x + a.w)) - size.w;
                if (base.x + fx >= x0) x = fx;
            },
            .left => if (base.x + x < x0) {
                const fx = a.x + a.w + (a.x - (x + size.w));
                if (base.x + fx + size.w <= x1) x = fx;
            },
        }
        x = std.math.clamp(base.x + x, x0, @max(x1 - size.w, x0)) - base.x;
        y = std.math.clamp(base.y + y, y0, @max(y1 - size.h, y0)) - base.y;
        return .{ .x = x - mg.left, .y = y - mg.top };
    }

    /// The image of a toplevel window with the images of its popups over
    /// it, at their places, as a screen shows them. The caller frees the pixels.
    pub fn composite(h: *Headless, gpa: std.mem.Allocator, w: *Window) !?Image {
        const base = h.image(w) orelse return null;
        const out: Image = .{ .width = base.width, .height = base.height, .pixels = try gpa.dupe(u8, base.pixels) };
        for (h.windows.items) |r| {
            if (r.popup == null or r.win == w) continue;
            const img = r.surface.image orelse continue;
            var root = r.win;
            while (h.popupOf(root)) |p| root = p.parent;
            if (root != w) continue;
            const o = h.absPos(r.win);
            const ox: i64 = @intFromFloat(@round(@as(f32, @floatFromInt(o.x)) * w.scale));
            const oy: i64 = @intFromFloat(@round(@as(f32, @floatFromInt(o.y)) * w.scale));
            var y: u32 = 0;
            while (y < img.height) : (y += 1) {
                const dy = oy + y;
                if (dy < 0 or dy >= out.height) continue;
                var x: u32 = 0;
                while (x < img.width) : (x += 1) {
                    const dx = ox + x;
                    if (dx < 0 or dx >= out.width) continue;
                    // Source over with the premultiplied alpha of the popup.
                    const s = img.pixels[(@as(usize, y) * img.width + x) * 4 ..][0..4];
                    const d = out.pixels[(@as(usize, @intCast(dy)) * out.width + @as(usize, @intCast(dx))) * 4 ..][0..4];
                    const ia: u32 = 255 - s[3];
                    for (0..4) |i| d[i] = @intCast(@min(255, @as(u32, s[i]) + (@as(u32, d[i]) * ia + 127) / 255));
                }
            }
        }
        return out;
    }

    /// The `Popup` options of a window, or null for a toplevel window.
    pub fn popupOf(h: *Headless, w: *Window) ?plat.Popup {
        for (h.windows.items) |r| if (r.win == w) return r.popup;
        return null;
    }

    /// Gives a user action in a native menu to the core, as a native
    /// backend does: `opening` and `select` go to the menu handler at once
    /// when the core set one, and the other actions are queued.
    pub fn menuAction(h: *Headless, w: *Window, id: plat.MenuId, entry: i32, action: event.MenuAction) void {
        if (action == .opening or action == .select) if (h.menu_handler) |mh| return mh.call(mh.ctx, id, entry, action);
        h.menuEvent(w, id, entry, action);
    }

    /// Queues a `menu` event, as a user action in a native menu gives it.
    pub fn menuEvent(h: *Headless, w: *Window, id: plat.MenuId, entry: i32, action: event.MenuAction) void {
        h.queue.append(h.gpa, .{ .menu = .{ .window = w, .menu = id, .entry = entry, .action = action } }) catch {};
    }

    fn vNativeLook(ptr: *anyopaque) ?[]const u8 {
        return self(ptr).native_look;
    }

    fn vSystemMomentum(ptr: *anyopaque) bool {
        return self(ptr).system_momentum;
    }

    fn vTextSystem(ptr: *anyopaque) ?@import("../text/system.zig").System {
        return self(ptr).text_system;
    }

    fn vAppearance(ptr: *anyopaque) plat.Appearance {
        return self(ptr).system orelse .{ .dark = false };
    }

    fn vSystemColor(ptr: *anyopaque, index: u8) ?geom.Color {
        const h = self(ptr);
        return if (index < h.system_colors.len) h.system_colors[index] else null;
    }

    fn vReducedMotion(ptr: *anyopaque) bool {
        return self(ptr).reduced_motion;
    }

    /// Records the options of a dialog and gives the answer of the test.
    fn vFileDialog(ptr: *anyopaque, gpa: std.mem.Allocator, opts: *const plat.FileDialog) ?plat.FileDialogResult {
        const h = self(ptr);
        if (h.dialog_host) |f| return f(gpa, opts);
        h.dialog_kind = opts.kind;
        h.dialog_title.clearRetainingCapacity();
        h.dialog_title.appendSlice(h.gpa, opts.title) catch {};
        h.dialog_filters = opts.filters.len;
        h.dialog_multiple = opts.multiple;
        h.dialog_ext = @splat(0);
        @memcpy(h.dialog_ext[0..@min(opts.default_ext.len, 16)], opts.default_ext[0..@min(opts.default_ext.len, 16)]);
        const answer = h.dialog_answer orelse return null;
        const paths = gpa.alloc([]u8, answer.len) catch return null;
        for (answer, paths) |s, *p| p.* = gpa.dupe(u8, s) catch return null;
        return .{ .paths = paths, .filter = h.dialog_filter };
    }

    /// Sets the appearance of the system and queues the event of the change.
    pub fn setAppearance(h: *Headless, w: *Window, a: plat.Appearance) void {
        h.system = a;
        h.push(.{ .appearance = .{ .window = w } });
    }

    /// Sets a color of the system by index of GetSysColor and queues the
    /// event of the change, as WM_SYSCOLORCHANGE does on Windows.
    pub fn setSystemColor(h: *Headless, w: *Window, index: u8, c: ?geom.Color) void {
        h.system_colors[index] = c;
        h.push(.{ .appearance = .{ .window = w } });
    }

    /// As a phone does: the window keeps its pixels, so its logical size
    /// divides by the factor.
    fn vSetZoom(ptr: *anyopaque, w: *Window, f: f32) void {
        const h = self(ptr);
        if (h.zoom_host) |set| return set(w, f);
        const k = h.zoom / f;
        h.zoom = f;
        w.scale = f;
        const size: geom.Size = .{ .w = @intFromFloat(@round(@as(f32, @floatFromInt(w.size.w)) * k)), .h = @intFromFloat(@round(@as(f32, @floatFromInt(w.size.h)) * k)) };
        w.size = size;
        h.push(.{ .resize = .{ .window = w, .size = size } });
        h.push(.{ .scale = .{ .window = w, .scale = f } });
    }

    fn vTitlebarArea(ptr: *anyopaque, _: *Window, area: plat.TitlebarArea) plat.TitlebarSlots {
        const h = self(ptr);
        h.tb_calls += 1;
        h.tb_height = area.height;
        h.tb_holes.clearRetainingCapacity();
        h.tb_holes.appendSlice(h.gpa, area.holes) catch {};
        if (area.height < 0) return .{};
        return .{ .height = @max(area.height, 28), .left = h.tb_left, .right = 0 };
    }

    /// True when a press at x, y of the window moves it: on the bar of
    /// `titlebarArea`, outside the boxes of its widgets.
    pub fn dragsAt(h: *const Headless, x: i32, y: i32) bool {
        if (h.tb_height < 0) return false;
        if (y < 0 or y >= @as(i32, @intFromFloat(@max(h.tb_height, 28)))) return false;
        for (h.tb_holes.items) |r| if (x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h) return false;
        return true;
    }

    fn vDecorations(ptr: *anyopaque, _: *Window) plat.Decorations {
        return self(ptr).decor;
    }

    fn vWindowAction(ptr: *anyopaque, _: *Window, a: plat.WindowAction) void {
        const h = self(ptr);
        h.actions.append(h.gpa, a) catch {};
    }

    fn vSetWindowDark(ptr: *anyopaque, _: *Window, dark: bool) void {
        self(ptr).window_dark = dark;
    }

    fn vSetOrientation(ptr: *anyopaque, _: *Window, o: plat.Orientation) void {
        self(ptr).orientation = o;
    }

    fn vOwnKeyboard(ptr: *anyopaque, _: *Window, on: bool) void {
        self(ptr).own_keyboard = on;
    }

    fn vTextInput(ptr: *anyopaque, _: *Window, on: bool, rect: geom.Rect) void {
        const h = self(ptr);
        h.ime_on = on;
        h.ime_rect = rect;
        h.ime_calls += 1;
    }

    fn freeTexts(h: *Headless, list: *std.ArrayListUnmanaged([]u8)) void {
        for (list.items) |s| h.gpa.free(s);
        list.clearRetainingCapacity();
    }

    /// Queues a `preedit` event as an input method gives it.
    pub fn imePreedit(h: *Headless, w: *Window, text: []const u8, caret: u32) !void {
        const s = try h.gpa.dupe(u8, text);
        try h.ime_texts.append(h.gpa, s);
        h.push(.{ .preedit = .{ .window = w, .text = s, .caret = caret } });
    }

    /// Queues a `commit` event as an input method gives it.
    pub fn imeCommit(h: *Headless, w: *Window, text: []const u8) !void {
        const s = try h.gpa.dupe(u8, text);
        try h.ime_texts.append(h.gpa, s);
        h.push(.{ .commit = .{ .window = w, .text = s } });
    }

    fn vClipboardSet(ptr: *anyopaque, _: []const u8, data: []const u8) void {
        const h = self(ptr);
        h.clip_set.clearRetainingCapacity();
        h.clip_set.appendSlice(h.gpa, data) catch {};
        h.clip_foreign = null;
    }

    fn vClipboardGet(ptr: *anyopaque, gpa: std.mem.Allocator, _: []const u8) ?[]u8 {
        const text = self(ptr).clip_foreign orelse return null;
        return gpa.dupe(u8, text) catch null;
    }

    fn vSetCursor(ptr: *anyopaque, _: *Window, shape: plat.Cursor) void {
        const h = self(ptr);
        h.cursor = shape;
        h.cursor_calls += 1;
    }

    /// `ztk::clock set`: the clock of the animations stops at `us`, and
    /// moves only with the next `set`. The timers of `after` go on with
    /// the clock of the backend, real or virtual.
    fn vSetTime(ptr: *anyopaque, us: i64) void {
        const h = self(ptr);
        h.set_us = us;
    }

    fn vClockRuns(ptr: *anyopaque) bool {
        const h = self(ptr);
        return h.clock_runs orelse (h.real_clock and h.set_us == null);
    }

    fn vTimerUs(ptr: *anyopaque) i64 {
        const h = self(ptr);
        if (h.real_clock) h.now_us = host.nowUs();
        return h.now_us;
    }

    fn self(ptr: *anyopaque) *Headless {
        return @ptrCast(@alignCast(ptr));
    }

    fn vDeinit(ptr: *anyopaque) void {
        self(ptr).deinit();
    }

    fn vCreateWindow(ptr: *anyopaque, opts: plat.WindowOptions) anyerror!*Window {
        const h = self(ptr);
        const w = try h.gpa.create(Window);
        errdefer h.gpa.destroy(w);
        w.* = .{ .size = opts.size };
        if (opts.popup) |p| {
            w.scale = p.parent.scale;
            w.pos = h.place(p, opts.size);
        }
        const surf = try h.gpa.create(Surface);
        errdefer h.gpa.destroy(surf);
        surf.* = .{ .host = h, .atlas = Atlas.init(h.gpa), .popup = opts.popup != null, .win = w };
        try h.windows.append(h.gpa, .{ .win = w, .surface = surf, .popup = opts.popup });
        return w;
    }

    fn vDestroyWindow(ptr: *anyopaque, w: *Window) void {
        const h = self(ptr);
        var i: usize = 0;
        while (i < h.queue.items.len) {
            if (h.queue.items[i].window() == w) _ = h.queue.orderedRemove(i) else i += 1;
        }
        for (h.windows.items, 0..) |r, k| if (r.win == w) {
            freeSurface(h, r.surface);
            _ = h.windows.orderedRemove(k);
            break;
        };
        h.gpa.destroy(w);
    }

    fn vSetTitle(_: *anyopaque, _: *Window, _: []const u8) void {}

    fn vRequestSize(ptr: *anyopaque, w: *Window, size: geom.Size) void {
        if (self(ptr).fixed_size) return;
        self(ptr).resize(w, size);
    }

    fn vSetMinSize(ptr: *anyopaque, w: *Window, size: geom.Size) void {
        for (self(ptr).windows.items) |*r| if (r.win == w) {
            r.min = size;
        };
    }

    fn vSetMaxSize(ptr: *anyopaque, w: *Window, size: geom.Size) void {
        for (self(ptr).windows.items) |*r| if (r.win == w) {
            r.max = size;
        };
    }

    /// The largest size of the last `setMaxSize` of a window.
    pub fn maxSize(h: *Headless, w: *const Window) geom.Size {
        for (h.windows.items) |r| if (r.win == w) return r.max;
        return .{};
    }

    /// The least size of the last `setMinSize` of a window.
    pub fn minSize(h: *Headless, w: *const Window) geom.Size {
        for (h.windows.items) |r| if (r.win == w) return r.min;
        return .{};
    }

    fn vSetVisible(ptr: *anyopaque, w: *Window, on: bool) void {
        for (self(ptr).windows.items) |*r| if (r.win == w) {
            r.visible = on;
        };
    }

    /// True when the window is on the screen: not hidden by `wm withdraw`.
    pub fn visible(h: *const Headless, w: *Window) bool {
        for (h.windows.items) |r| if (r.win == w) return r.visible;
        return false;
    }

    fn vRequestFrame(ptr: *anyopaque, w: *Window) void {
        const h = self(ptr);
        h.frames_requested += 1;
        for (h.windows.items) |*r| if (r.win == w) {
            r.frame_wanted = true;
        };
    }

    /// The time of the next frame of a window: now, or with `real_clock`
    /// one `frame_us` after its last frame.
    fn frameDue(h: *const Headless, r: WinRec) i64 {
        if (!h.real_clock or r.quick < quick_frames) return h.now_us;
        const last = r.last_frame_us orelse return h.now_us;
        return @max(h.now_us, last + h.frame_us);
    }

    fn vFramesNow(ptr: *anyopaque) void {
        for (self(ptr).windows.items) |*r| if (r.frame_wanted) {
            r.now = true;
        };
    }

    /// Frames in a row, each less than `frame_us` after the one before,
    /// that come at once: a pacing starts only in a loop of frames.
    const quick_frames = 3;

    fn pending(h: *const Headless) bool {
        if (h.queue.items.len > 0) return true;
        for (h.windows.items) |r| if (r.frame_wanted and h.frameDue(r) <= h.now_us) return true;
        return false;
    }

    /// The time to the first frame that waits for its time, or null.
    fn nextFrameIn(h: *const Headless) ?i64 {
        var best: ?i64 = null;
        for (h.windows.items) |r| if (r.frame_wanted) {
            const d = h.frameDue(r) - h.now_us;
            best = if (best) |b| @min(b, d) else d;
        };
        return best;
    }

    /// The longest sleep of `wait` with `real_clock`. The loop polls
    /// pipes and sockets with timers, and no file descriptor ends the
    /// sleep, so a wait with no timeout sleeps this long and returns.
    const max_sleep_us = 10_000;

    fn vWake(ptr: *anyopaque) void {
        if (self(ptr).wake) |w| w.signal();
        if (hostloop.loop) |l| l.wake();
    }

    fn vWait(ptr: *anyopaque, timeout_us: ?i64) void {
        const h = self(ptr);
        if (h.real_clock) h.now_us = host.nowUs();
        if (h.pending()) return;
        if (h.real_clock) {
            var t = @min(timeout_us orelse max_sleep_us, max_sleep_us);
            if (h.nextFrameIn()) |f| t = @min(t, f);
            // A run loop of the system, such as the one of WKWebView,
            // runs in place of the sleep (sys/hostloop.zig).
            if (hostloop.loop) |l| if (l.run(@max(t, 0))) {
                h.now_us = host.nowUs();
                return;
            };
            if (h.wake) |w| {
                // A wait on Windows can end before the clock of `nowUs`
                // moved by `t`, as a sleep can (host.sleepUs), so with no
                // signal it waits again for the rest.
                const end = host.nowUs() + t;
                while (true) {
                    const left = end - host.nowUs();
                    if (left <= 0 or w.wait(@intCast(@divFloor(left + 999, 1000)))) break;
                }
            } else host.sleepUs(t);
            h.now_us = host.nowUs();
            return;
        }
        if (hostloop.loop) |l| _ = l.run(0);
        if (timeout_us) |t| h.now_us += @max(t, 0);
    }

    fn vPoll(ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void {
        const h = self(ptr);
        // The texts of the last poll are done. The texts of this poll stay until the next one.
        h.freeTexts(&h.ime_texts_old);
        std.mem.swap(std.ArrayListUnmanaged([]u8), &h.ime_texts, &h.ime_texts_old);
        try out.appendSlice(gpa, h.queue.items);
        h.queue.clearRetainingCapacity();
        if (h.real_clock) h.now_us = host.nowUs();
        // `framesNow` holds for this poll only.
        defer for (h.windows.items) |*r| {
            r.now = false;
        };
        for (h.windows.items) |*r| if (r.frame_wanted and (r.now or h.frameDue(r.*) <= h.now_us)) {
            r.frame_wanted = false;
            if (r.last_frame_us) |l| {
                r.quick = if (h.now_us - l < h.frame_us) r.quick +| 1 else 0;
            }
            r.last_frame_us = h.now_us;
            try out.append(gpa, .{ .frame = .{ .window = r.win, .time_us = h.set_us orelse h.now_us } });
        };
    }

    fn vNowUs(ptr: *anyopaque) i64 {
        const h = self(ptr);
        if (h.real_clock) h.now_us = host.nowUs();
        return h.set_us orelse h.now_us;
    }

    fn freeSurface(h: *Headless, surf: *Surface) void {
        if (surf.back.image == null) if (surf.image) |im| h.gpa.free(im.pixels);
        surf.back.deinit(h.gpa);
        surf.atlas.deinit();
        h.gpa.destroy(surf);
    }

    /// The target of a window. It runs on the render thread: it applies the
    /// atlas patches to its own copy of the page and draws with the CPU renderer.
    fn vTarget(ptr: *anyopaque, w: *Window) Target {
        const h = self(ptr);
        for (h.windows.items) |r| if (r.win == w) return .{ .ctx = r.surface, .draw = drawFrame, .maps = true };
        unreachable;
    }

    fn drawFrame(ctx: *anyopaque, frame: *const Frame) anyerror!void {
        const surf: *Surface = @ptrCast(@alignCast(ctx));
        const h = surf.host;
        _ = h.draws_started.fetchAdd(1, .release);
        if (h.draw_delay_ms > 0) {
            @import("../sys/host.zig").sleepUs(@as(i64, h.draw_delay_ms) * 1000);
        }
        for (frame.patches.items) |p| try surf.atlas.applyPatch(p);
        h.patches_applied +%= @intCast(frame.patches.items.len);
        const layer = h.layer_main != null and surf.win != h.layer_main and !surf.popup;
        if (h.skip_draw and !(surf.popup and h.draw_popups) and !layer) {
            h.frames_drawn += 1;
            return;
        }
        const scene = &frame.scene;
        if (h.damage_only) {
            // The back image keeps the last frame: draw only what changed.
            if (surf.back.image == null) if (surf.image) |im| h.gpa.free(im.pixels);
            const d = try surf.back.draw(h.gpa, scene, &surf.atlas, frame.patches.items);
            h.last_draw = .{ .pixels = d.damage.pixels(), .areas = @intCast(d.damage.n), .quads = @intCast(scene.quads.items.len) };
            surf.image = surf.back.image;
            h.frames_drawn += 1;
            return;
        }
        const need = @as(usize, scene.width) * scene.height * 4;
        if (surf.image == null or surf.image.?.pixels.len != need or surf.image.?.width != scene.width) {
            if (surf.image) |im| h.gpa.free(im.pixels);
            surf.image = null;
            surf.image = .{ .width = scene.width, .height = scene.height, .pixels = try h.gpa.alloc(u8, need) };
        }
        cpu.render(scene, &surf.atlas, &surf.image.?);
        h.frames_drawn += 1;
    }

    /// The last image drawn to the window.
    /// The atlas page of the surface of a window, as the render target has it.
    pub fn atlasPage(h: *Headless, w: *Window) ?[]const u8 {
        for (h.windows.items) |r| if (r.win == w) return r.surface.atlas.page();
        return null;
    }

    /// The RGBA image page of the atlas of a window, 4 bytes for each texel.
    pub fn imagePage(h: *Headless, w: *Window) ?[]const u8 {
        for (h.windows.items) |r| if (r.win == w) return r.surface.atlas.imagePage();
        return null;
    }

    /// The rows of the image of a window that changed since the frame
    /// `seen.*`, with `damage_only`; all rows without it.
    pub fn changedRows(h: *Headless, w: *Window, seen: *u64) [2]u32 {
        for (h.windows.items) |r| if (r.win == w) {
            if (h.damage_only) return r.surface.back.rowsSince(seen);
            const im = r.surface.image orelse return .{ 0, 0 };
            return .{ 0, im.height };
        };
        return .{ 0, 0 };
    }

    pub const Drawn = struct { image: Image, rows: [2]u32 };

    /// The image of the target `ctx` (`platform.Platform.target`) after a
    /// draw of it, and the rows that changed since the frame `seen.*`, with
    /// `damage_only`. Only the thread that draws the target calls it.
    pub fn drawn(ctx: *anyopaque, seen: *u64) ?Drawn {
        const surf: *Surface = @ptrCast(@alignCast(ctx));
        const im = surf.image orelse return null;
        return .{ .image = im, .rows = surf.back.rowsSince(seen) };
    }

    /// Copies the image of the target `ctx` after a draw into DST, XRGB8888
    /// pixels of a screen of W by H with no gap between the rows: only the
    /// areas that changed since the frame `seen.*`, with `damage_only`.
    /// Gives false, and copies nothing, when the image has another size.
    /// Only the thread that draws the target calls it.
    pub fn copyTo(ctx: *anyopaque, dst: []u8, w: u32, h: u32, seen: *u64) bool {
        const surf: *Surface = @ptrCast(@alignCast(ctx));
        const im = surf.back.image orelse return false;
        if (im.width != w or im.height != h) return false;
        _ = surf.back.copy(dst, seen, false);
        return true;
    }

    /// The changed areas of the last draw of the target `ctx`, with
    /// `damage_only`.
    pub fn lastDamage(ctx: *anyopaque) @import("../render/renderer.zig").Damage {
        const surf: *Surface = @ptrCast(@alignCast(ctx));
        const b = &surf.back;
        return b.hist[b.seq % b.hist.len];
    }

    pub fn image(h: *Headless, w: *Window) ?Image {
        for (h.windows.items) |r| if (r.win == w) return r.surface.image;
        return null;
    }

    // ---- test controls ----

    pub fn push(h: *Headless, e: Event) void {
        h.queue.append(h.gpa, e) catch @panic("out of memory in the headless queue");
    }

    fn timeMs(h: *const Headless) u32 {
        return @truncate(@as(u64, @intCast(@max(h.now_us, 0))) / 1000);
    }

    fn currentMods(h: *const Headless) Mods {
        var m = h.mods;
        m.button1 = h.buttons & 1 != 0;
        m.button2 = h.buttons & 2 != 0;
        m.button3 = h.buttons & 4 != 0;
        m.button4 = h.buttons & 8 != 0;
        m.button5 = h.buttons & 16 != 0;
        return m;
    }

    /// Moves the clock.
    pub fn advance(h: *Headless, ms: i64) void {
        h.now_us += ms * 1000;
        if (h.set_us) |*t| t.* += ms * 1000;
    }

    pub fn pointerMove(h: *Headless, w: *Window, x: f32, y: f32) void {
        h.px = x;
        h.py = y;
        h.push(.{ .motion = .{ .window = w, .x = x, .y = y, .mods = h.currentMods(), .time_ms = h.timeMs() } });
        w.feedPointer(x, y);
    }

    pub fn pointerButton(h: *Headless, w: *Window, button: u8, pressed: bool) void {
        const before = h.currentMods();
        h.push(.{ .button = .{ .window = w, .button = button, .pressed = pressed, .x = h.px, .y = h.py, .mods = before, .time_ms = h.timeMs() } });
        if (button >= 1 and button <= 5) {
            const bit: u8 = @as(u8, 1) << @intCast(button - 1);
            if (pressed) h.buttons |= bit else h.buttons &= ~bit;
        }
    }

    /// Moves the pointer, presses button 1, and releases it.
    pub fn click(h: *Headless, w: *Window, x: f32, y: f32) void {
        h.pointerMove(w, x, y);
        h.pointerButton(w, 1, true);
        h.pointerButton(w, 1, false);
    }

    /// A wheel or touchpad scroll at the pointer, in wheel steps: 1 is one
    /// step down (dy) or right (dx).
    pub fn pointerScroll(h: *Headless, w: *Window, dx: f32, dy: f32) void {
        h.push(.{ .scroll = .{ .window = w, .dx = dx, .dy = dy, .x = h.px, .y = h.py, .mods = h.currentMods(), .time_ms = h.timeMs() } });
    }

    /// A scroll of a trackpad at the pointer, in logical pixels, with down
    /// and right positive (#830).
    pub fn pointerPan(h: *Headless, w: *Window, dx: f32, dy: f32) void {
        h.pointerPanPhase(w, dx, dy, .none);
    }

    /// A scroll of a trackpad with the phase of AppKit (ztk#1957).
    pub fn pointerPanPhase(h: *Headless, w: *Window, dx: f32, dy: f32, phase: event.ScrollPhase) void {
        h.push(.{ .scroll = .{ .window = w, .dx = dx, .dy = dy, .x = h.px, .y = h.py, .mods = h.currentMods(), .time_ms = h.timeMs(), .pixels = true, .phase = phase } });
    }

    pub fn pointerLeave(h: *Headless, w: *Window) void {
        h.push(.{ .leave = .{ .window = w } });
    }

    fn pushKey(h: *Headless, w: *Window, sym: u32, pressed: bool, text: []const u8, mods: Mods) void {
        var k: Event = .{ .key = .{
            .window = w,
            .keysym = sym,
            .keycode = sym,
            .pressed = pressed,
            .repeat = false,
            .mods = mods,
            .time_ms = h.timeMs(),
        } };
        const n = @min(text.len, k.key.text.len);
        @memcpy(k.key.text[0..n], text[0..n]);
        k.key.text_len = @intCast(n);
        h.push(k);
    }

    /// A key event by key symbol name. A printable key with no control
    /// or alt modifier gives its text.
    pub fn key(h: *Headless, w: *Window, name: []const u8, pressed: bool) !void {
        const sym = keysym.fromName(name) orelse return error.UnknownKeysym;
        const m = h.currentMods();
        var buf: [4]u8 = undefined;
        var text: []const u8 = "";
        if (pressed and sym >= 0x20 and sym < 0x7f and !m.control and !m.mod1) {
            buf[0] = @intCast(sym);
            text = buf[0..1];
        }
        h.pushKey(w, sym, pressed, text, m);
    }

    /// A key down and a key up.
    pub fn press(h: *Headless, w: *Window, name: []const u8) !void {
        try h.key(w, name, true);
        try h.key(w, name, false);
    }

    /// A press and a release for each character, with its key symbol and
    /// its UTF-8. A capital letter has the shift modifier.
    pub fn typeText(h: *Headless, w: *Window, utf8: []const u8) !void {
        var it = (try std.unicode.Utf8View.init(utf8)).iterator();
        while (it.nextCodepointSlice()) |s| {
            const cp = try std.unicode.utf8Decode(s);
            var m = h.currentMods();
            if (cp >= 'A' and cp <= 'Z') m.shift = true;
            const sym = keysym.fromCodepoint(cp);
            h.pushKey(w, sym, true, s, m);
            h.pushKey(w, sym, false, "", m);
        }
    }

    pub fn setMods(h: *Headless, mods: Mods) void {
        h.mods = mods;
    }

    pub fn resize(h: *Headless, w: *Window, size: geom.Size) void {
        w.size = size;
        h.push(.{ .resize = .{ .window = w, .size = size } });
    }

    pub fn setScale(h: *Headless, w: *Window, scale: f32) void {
        w.scale = scale;
        h.push(.{ .scale = .{ .window = w, .scale = scale } });
    }

    pub fn setFocused(h: *Headless, w: *Window, focused: bool) void {
        h.push(.{ .focus = .{ .window = w, .focused = focused } });
    }

    pub fn close(h: *Headless, w: *Window) void {
        h.push(.{ .close = .{ .window = w } });
    }

    /// Queues the `touch` event of a finger, as a phone backend gives it.
    pub fn touch(h: *Headless, w: *Window, id: u32, phase: event.TouchPhase, x: f32, y: f32) void {
        h.push(.{ .touch = .{ .window = w, .id = id, .phase = phase, .x = x, .y = y, .time_ms = h.timeMs() } });
    }

    /// Queues a step of the pinch of a trackpad, with the scale since its start.
    pub fn pinch(h: *Headless, w: *Window, phase: event.TouchPhase, scale: f32, x: f32, y: f32) void {
        h.push(.{ .pinch = .{ .window = w, .phase = phase, .scale = scale, .x = x, .y = y, .mods = .{}, .time_ms = h.timeMs() } });
    }

    pub fn lifecycle(h: *Headless, state: event.Lifecycle) void {
        h.push(.{ .lifecycle = .{ .state = state } });
    }

    pub fn insets(h: *Headless, w: *Window, safe: geom.Insets, keyboard: i32) void {
        h.push(.{ .insets = .{ .window = w, .safe = safe, .keyboard = keyboard } });
    }

    pub fn deleteSurrounding(h: *Headless, w: *Window, before: u32, after: u32) void {
        h.push(.{ .delete_surrounding = .{ .window = w, .before = before, .after = after } });
    }

    pub fn cursorMove(h: *Headless, w: *Window, offset: i32) void {
        h.push(.{ .cursor_move = .{ .window = w, .offset = offset } });
    }
};
