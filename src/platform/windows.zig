//! The Win32 backend. Each toplevel is a window of one window class. The
//! window procedure turns the messages of a window into `Event` values
//! in the queue of the backend. `wait` blocks in
//! `MsgWaitForMultipleObjectsEx` on the message queue of the thread and
//! the frame timer. `poll` dispatches the messages of the thread and
//! then moves the queue to the caller.
//!
//! The process is per-monitor aware (version 2). The scale of a window
//! is its DPI divided by 96. `WM_DPICHANGED` sets the new scale, gives a
//! `scale` event, and moves the window to the rectangle that the message
//! suggests. The size of a window is its client size divided by the
//! scale, in logical pixels.
//!
//! The frame clock is a high-resolution waitable timer. `requestFrame`
//! arms it for the next tick at 60 frames in each second, and the tick
//! gives one `frame` event for each window that asked for one.
//!
//! The target of a window runs on the render thread. It applies the
//! atlas patches to its own copy of the page. With Direct3D 12, it draws
//! into the swapchain of the window and presents it. Without a device,
//! the CPU renderer draws into an image, and the rows that changed since
//! the last frame go to the window with `SetDIBitsToDevice`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const w32 = @import("win32.zig");

/// The known folder Saved Games of the user (`FOLDERID_SavedGames`), in
/// UTF-8, or null when the system has none.
pub fn savedGamesDir(gpa: std.mem.Allocator) ?[]u8 {
    return knownDir(gpa, &w32.FOLDERID_SavedGames);
}

/// The known folder Documents of the user (`FOLDERID_Documents`, `tk
/// documents`), in UTF-8, or null when the system gives none.
pub fn documentsDir(gpa: std.mem.Allocator) ?[]u8 {
    return knownDir(gpa, &w32.FOLDERID_Documents);
}

fn knownDir(gpa: std.mem.Allocator, id: anytype) ?[]u8 {
    var p: ?[*:0]u16 = null;
    const hr = w32.SHGetKnownFolderPath(id, 0, null, &p);
    defer w32.CoTaskMemFree(p);
    if (hr < 0) return null;
    const s = p orelse return null;
    return std.unicode.utf16LeToUtf8Alloc(gpa, std.mem.span(s)) catch null;
}
/// The time of a message in milliseconds on the clock of `now_us`, from
/// the tick count now and the tick count of the message, both in
/// milliseconds that wrap at 32 bits.
pub fn msgTimeAt(now_us: i64, tick_now: u32, tick_msg: u32) u32 {
    const now_ms: u32 = @truncate(@as(u64, @intCast(@divFloor(now_us, 1000))));
    return now_ms -% (tick_now -% tick_msg);
}

const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const plat = @import("platform.zig");
const host = @import("../sys/host.zig");
const Event = event.Event;
const Window = plat.Window;
const Platform = plat.Platform;
const Frame = @import("../scene.zig").Frame;
const Target = @import("../render/thread.zig").Target;
const Atlas = @import("../text/atlas.zig").Atlas;
const cpu = @import("../render/cpu.zig");
const renderer = @import("../render/renderer.zig");
const Image = renderer.Image;
const d3d12 = @import("../render/d3d12.zig");
const winkeys = @import("winkeys.zig");
const keysym_mod = @import("../base/keysym.zig");
const Mods = event.Mods;
const Cursor = plat.Cursor;
const tsf = @import("tsf.zig");
const textdoc = @import("textdoc.zig");
const winmenu = @import("winmenu.zig");
const wintray = @import("wintray.zig");
const wincursor = @import("wincursor.zig");
const winicon = @import("winicon.zig");
const dwrite = @import("dwrite.zig");
const windrop = @import("windrop.zig");
const windialog = @import("windialog.zig");
const winbox = @import("winbox.zig");
const winstate = @import("winstate.zig");
const wincaption = @import("wincaption.zig");
const winspell = @import("winspell.zig");
const winjump = @import("winjump.zig");
const winuia = @import("winuia.zig");
const winassoc = @import("winassoc.zig");
const windrag = @import("windrag.zig");
const wintaskbar = @import("wintaskbar.zig");
const winrecent = @import("winrecent.zig");
const winhotkey = @import("winhotkey.zig");
const winshare = @import("winshare.zig");
const windark = @import("windark.zig");

pub const Renderer = enum { auto, d3d12, cpu };

pub const Options = struct {
    /// False: the windows stay hidden. The tests use it.
    visible: bool = true,
    renderer: Renderer = .auto,
    /// Use the WARP adapter of Direct3D 12.
    warp: bool = false,
};

const class_name = std.unicode.utf8ToUtf16LeStringLiteral("ztk");
const frame_us: i64 = 16_667;
const max_ranges = 16;

/// The id of the timer of a window during its live resize, and its
/// period: about one frame at 60 Hz.
const live_timer: usize = 0x7a6c;
/// The end of the pinch of a precision touchpad: 150 ms with no step.
const pinch_timer: usize = 0x7a6d;
const pinch_end_ms: u32 = 150;
/// The steps of a wheel that zoom by e (#2422): the factor of a step of
/// `raw` is exp(raw / pinch_k). A browser counts 100 for each 120 of
/// Windows and zooms by exp(-deltaY / 300): 300 * 120 / 100 is 360.
const pinch_k: f32 = 360;
const live_tick_ms: u32 = 16;

/// What the render thread owns for one window.
const Surface = struct {
    host: *Win32,
    hwnd: w32.HWND,
    atlas: Atlas,
    gpu: ?*d3d12.D3D12 = null,
    swap: ?*d3d12.Target = null,
    /// The window has no redirection bitmap, and the swapchain shows
    /// through DirectComposition with its alpha, so the backdrop of the
    /// system shows where a frame is clear.
    composition: bool = false,
    image: ?Image = null,
    prev: ?Image = null,
    /// Rows in BGRA for `SetDIBitsToDevice`.
    rows: []u8 = &.{},
};

const WinRec = struct {
    win: *Window,
    hwnd: w32.HWND,
    host: *Win32,
    /// A popup window of a popover (#2414): its parent, and true when it
    /// takes the pointer and closes at a press outside it.
    popup: ?struct { parent: *WinRec, grab: bool } = null,
    /// The system backdrop that the materials of the last frame set
    /// (`backdrop` of a sheet), or null when they set none.
    material_backdrop: ?plat.Backdrop = null,
    /// The backdrop that the app chose with `ztk::win::backdrop`, such as
    /// `tabbed` (Mica Alt) for a window with tabs, or null: the
    /// materials of the frames then keep it (ztk#1078).
    chosen_backdrop: ?plat.Backdrop = null,
    frame_wanted: bool = false,
    surface: *Surface,
    /// The shape over the client area, from `setCursor`.
    cursor: ?w32.HCURSOR = null,
    /// The cursor `none`: the client area shows no pointer.
    cursor_hidden: bool = false,
    /// True after `TrackMouseEvent`, until `WM_MOUSELEAVE`.
    tracking: bool = false,
    /// The time of the last wheel message with a fine delta: a precision
    /// touchpad (#830). A message until 250 ms after it is pixels too.
    fine_ms: ?u32 = null,
    /// The scale of the pinch that runs, since its start (#2422).
    pinch: ?f32 = null,
    /// The distance of the fingers at the start of a zoom gesture of a
    /// touch screen.
    zoom_d0: f32 = 1,
    /// The text store of the input method, when TSF exists.
    store: ?*tsf.Store = null,
    /// The dark scheme of the app, for the menu bar (`windark.zig`).
    dark: bool = false,
    /// The menu bar of the window and the id of its menu.
    bar: ?w32.HMENU = null,
    bar_id: plat.MenuId = 0,
    /// The state of the taskbar button, for the message of the button.
    taskbar: plat.Taskbar = .{},
    /// The OLE drop target of the window, when it takes drops.
    drop: ?*windrop.Target = null,
    /// The buttons of the thumbnail of the taskbar button (`ztk::win::thumbbar`).
    thumbs: wintaskbar.Thumbs = .{},
    /// The zoomed state that `wm` asked for, for a window that is hidden.
    zoom_wanted: bool = false,
    /// True between `WM_ENTERSIZEMOVE` and `WM_EXITSIZEMOVE`: the modal
    /// loop of a drag of the edge or the title bar runs.
    sizing: bool = false,
    /// True once the script gave the window a place (`wm geometry +X+Y`)
    /// or the person moved or sized it. Until then a new size keeps the
    /// window in the work area of its monitor (`fitInWork`, ztk#2597).
    placed: bool = false,
    /// True while a change of its menu builds the bar of the window again
    /// (`attachBar`): a `WM_SIZE` then comes from a wrap of the bar.
    bar_rebuild: bool = false,
    /// True while the live resize of the core draws the window, so a
    /// `WM_SIZE` that its script makes draws no frame of its own.
    live_drawing: bool = false,
    iconic_wanted: bool = false,
    /// The style and the rect before a full screen of `wm attributes`.
    fullscreen: ?winstate.Saved = null,
    /// The icons of the window from `wm iconphoto`, which it owns.
    icons: winicon.Pair = .{},
    /// The buttons that are down, bit 0 for button 1.
    buttons: u8 = 0,
    /// The bar of `ztk::titlebar` in the place of the caption, while the
    /// window has one (`wincaption.zig`).
    caption: ?wincaption.Caption = null,

    /// True when the client area has the place of the caption. A window
    /// with a menu bar keeps its caption: the menu bar is part of the
    /// frame, under the caption.
    fn noCaption(r: *const WinRec) bool {
        return r.caption != null and r.bar == null;
    }
};

pub const Win32 = struct {
    gpa: std.mem.Allocator,
    opts: Options,
    inst: ?w32.HINSTANCE,
    queue: std.ArrayListUnmanaged(Event) = .empty,
    /// The function of the core that lists the accessible nodes of a
    /// window, for UI Automation.
    access: ?plat.AccessTree = null,
    /// The function of the core that lays out and draws a window at once
    /// (`setLiveResize`), for each size of a drag of its edge.
    live_resize: ?plat.LiveResize = null,
    windows: std.ArrayListUnmanaged(*WinRec) = .empty,
    timer: w32.HANDLE,
    timer_armed: bool = false,
    /// An event of auto reset that another thread sets to end `vWait`
    /// (#827). Null when the system gave none.
    wake_event: ?w32.HANDLE = null,
    /// The keysym of each key that is down, by scan code with the extended bit, so a release has the keysym of its press.
    down_syms: [512]u32 = @splat(0),
    /// The first half of a surrogate pair of `WM_CHAR`.
    high_surrogate: u16 = 0,
    /// The sequence number of the clipboard after the last `clipboardSet`.
    own_seq: u32 = 0,
    /// The thread manager of TSF, or null with no input method.
    tsf: ?tsf.Tsf = null,
    /// The spell checkers of Windows, made at the first check.
    spell: ?winspell.Spell = null,
    /// The texts of the input method events, freed one `poll` later.
    ime_texts: std.ArrayListUnmanaged([]u8) = .empty,
    ime_texts_old: std.ArrayListUnmanaged([]u8) = .empty,
    /// The native menus, and the handler of the core for their menu loop.
    menus: winmenu.Menus,
    menu_handler: ?plat.MenuHandler = null,
    /// The icons in the notification area.
    trays: wintray.Trays,
    /// The hands that Windows lacks, made from the art of ztk.
    hands: wincursor.Cache = .{},
    /// The photos of `wm iconphoto -default`, copied, for each window made
    /// after it.
    default_icons: []plat.TrayIcon = &.{},
    /// The DirectWrite backend of the fonts, made at the first request.
    dwrite: ?*dwrite.DWrite = null,
    taskbar: wintaskbar.Taskbar,
    /// The shortcuts of `hotkeyAdd`: the id and its window, and the next id.
    hotkeys: std.ArrayListUnmanaged(struct { id: u32, hwnd: w32.HWND }) = .empty,
    hotkey_next: u32 = 1,
    /// The window of the open share sheet, and the app of the last
    /// `shared` event, until the next poll.
    share_window: ?*Window = null,
    share_app: [256]u8 = undefined,
    last_frame_us: i64 = 0,
    /// Counts of the frames that each output drew, for the tests.
    gpu_frames: std.atomic.Value(u32) = .init(0),
    cpu_frames: std.atomic.Value(u32) = .init(0),

    pub fn init(gpa: std.mem.Allocator, opts: Options) !*Win32 {
        // The call fails when the process already has an awareness. The backend goes on with it.
        _ = w32.SetProcessDpiAwarenessContext(w32.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        const inst = w32.GetModuleHandleW(null);
        const cls: w32.WNDCLASSEXW = .{
            .style = w32.CS_HREDRAW | w32.CS_VREDRAW,
            .lpfnWndProc = wndProc,
            .hInstance = inst,
            .hCursor = w32.LoadCursorW(null, w32.IDC_ARROW),
            .lpszClassName = class_name,
        };
        // A second backend in the process finds the class registered.
        _ = w32.RegisterClassExW(&cls);
        // A manual reset keeps the tick signaled after the wait, so `poll` sees it.
        const timer = w32.CreateWaitableTimerExW(null, null, w32.CREATE_WAITABLE_TIMER_MANUAL_RESET | w32.CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, w32.TIMER_ALL_ACCESS) orelse return error.NoTimer;
        const b = try gpa.create(Win32);
        b.* = .{ .gpa = gpa, .opts = opts, .inst = inst, .timer = timer, .menus = .{ .gpa = gpa }, .trays = wintray.Trays.init(gpa), .taskbar = wintaskbar.Taskbar.init() };
        b.tsf = tsf.Tsf.init() catch null;
        b.wake_event = w32.CreateEventW(null, 0, 0, null);
        return b;
    }

    pub fn deinit(b: *Win32) void {
        // An icon goes away with the window that owns it, so the trays go first.
        b.trays.deinit();
        b.freeDefaultIcons();
        if (b.dwrite) |d| d.deinit();
        b.taskbar.deinit();
        for (b.hotkeys.items) |k| winhotkey.unregister(k.hwnd, k.id);
        b.hotkeys.deinit(b.gpa);
        while (b.windows.items.len > 0) destroy(b, b.windows.items[b.windows.items.len - 1].win);
        b.windows.deinit(b.gpa);
        // A cursor goes after the windows that show it.
        b.hands.deinit(b.gpa);
        b.queue.deinit(b.gpa);
        b.menus.deinit();
        if (b.tsf) |*m| m.deinit();
        if (b.spell) |*s| s.deinit();
        b.freeTexts(&b.ime_texts);
        b.freeTexts(&b.ime_texts_old);
        b.ime_texts.deinit(b.gpa);
        b.ime_texts_old.deinit(b.gpa);
        _ = w32.CloseHandle(b.timer);
        if (b.wake_event) |e| _ = w32.CloseHandle(e);
        b.gpa.destroy(b);
    }

    pub fn platform(b: *Win32) Platform {
        return .{ .ptr = b, .vtable = &vtable, .live = true, .thread_safe_draw = true, .native_menus = true, .system_soft_keyboard = true, .popups = true, .popovers = true, .popover_margin = false };
    }

    const vtable: Platform.VTable = .{
        .name = "windows",
        .deinit = vDeinit,
        .createWindow = vCreateWindow,
        .destroyWindow = vDestroyWindow,
        .setTitle = vSetTitle,
        .setVisible = vSetVisible,
        .requestSize = vRequestSize,
        .setMinSize = vSetMinSize,
        .requestFrame = vRequestFrame,
        .windowOrigin = vWindowOrigin,
        .screenSize = vScreenSize,
        .popupArea = vPopupArea,
        .moveWindow = vMoveWindow,
        .placeCorner = vPlaceCorner,
        .spellCheck = vSpellCheck,
        .spellSuggest = vSpellSuggest,
        .spellLearn = vSpellLearn,
        .wait = vWait,
        .wake = vWake,
        .poll = vPoll,
        .nowUs = vNowUs,
        .target = vTarget,
        // Direct3D 12 has the quad of an external image, and so does the
        // CPU renderer of a window with no GPU.
        .external_images = true,
        .setCursor = vSetCursor,
        .clipboardSet = vClipboardSet,
        .clipboardGet = vClipboardGet,
        .textInput = vTextInput,
        .textContext = vTextContext,
        .textCaret = vTextCaret,
        .appearance = vAppearance,
        .systemColor = vSystemColor,
        .menuSet = vMenuSet,
        .menuEntrySet = vMenuEntrySet,
        .menuDrop = vMenuDrop,
        .setMenuBar = vSetMenuBar,
        .postMenu = vPostMenu,
        .unpostMenu = vUnpostMenu,
        .setMenuHandler = vSetMenuHandler,
        .trayCreate = vTrayCreate,
        .traySet = vTraySet,
        .trayDrop = vTrayDrop,
        .nativeLook = vNativeLook,
        .textSystem = vTextSystem,
        .dropTypes = vDropTypes,
        .fileDialog = vFileDialog,
        .colorDialog = vColorDialog,
        .fontDialog = vFontDialog,
        .messageBox = vMessageBox,
        .setWindowState = vSetWindowState,
        .windowZoomed = vWindowZoomed,
        .setIconic = vSetIconic,
        .windowIconic = vWindowIconic,
        .setAccessTree = vSetAccessTree,
        .setLiveResize = vSetLiveResize,
        .accessFocus = vAccessFocus,
        .announce = vAnnounce,
        .reducedMotion = vReducedMotion,
        .wheelLines = vWheelLines,
        .winBackdrop = vWinBackdrop,
        .setMaterials = vSetMaterials,
        .titlebarArea = vTitlebarArea,
        .hasMaterials = vHasMaterials,
        .setWindowDark = vSetWindowDark,
        .setIcon = vSetIcon,
        .winJumpTasks = vWinJumpTasks,
        .winFileAssoc = vWinFileAssoc,
        .winThumbBar = vWinThumbBar,
        .dragStart = vDragStart,
        .taskbarSet = vTaskbarSet,
        .attention = vAttention,
        .recentAdd = vRecentAdd,
        .recentClear = vRecentClear,
        .hotkeyAdd = vHotkeyAdd,
        .hotkeyRemove = vHotkeyRemove,
        .shareShow = vShareShow,
    };

    fn self(ptr: *anyopaque) *Win32 {
        return @ptrCast(@alignCast(ptr));
    }

    fn vDeinit(ptr: *anyopaque) void {
        self(ptr).deinit();
    }

    fn push(b: *Win32, e: Event) void {
        b.queue.append(b.gpa, e) catch {};
    }

    pub fn recOf(b: *Win32, w: *Window) ?*WinRec {
        for (b.windows.items) |r| if (r.win == w) return r;
        return null;
    }

    fn scaleOf(hwnd: w32.HWND) f32 {
        const dpi = w32.GetDpiForWindow(hwnd);
        return @as(f32, @floatFromInt(if (dpi == 0) w32.USER_DEFAULT_SCREEN_DPI else dpi)) / 96.0;
    }

    /// The outer size of a window with a client area of `size` logical pixels.
    /// The size of the window for a client area of `size`. With no
    /// caption (`ztk::titlebar`) the client area starts at the top of the
    /// window.
    /// Grows a rectangle of the client area to the frame of the window, by
    /// the styles that the window has now: a window of `wm
    /// overrideredirect` has no frame.
    fn frameAround(hwnd: w32.HWND, r: *w32.RECT) void {
        const has_menu: w32.BOOL = if (w32.GetMenu(hwnd) != null) 1 else 0;
        const style: usize = @bitCast(w32.GetWindowLongPtrW(hwnd, winstate.GWL_STYLE));
        const ex: usize = @bitCast(w32.GetWindowLongPtrW(hwnd, winstate.GWL_EXSTYLE));
        const dpi = w32.GetDpiForWindow(hwnd);
        _ = w32.AdjustWindowRectExForDpi(r, @truncate(style), has_menu, @truncate(ex), dpi);
        // AdjustWindowRectEx counts one row of the menu bar: SM_CYMENU,
        // the row of the bar and the line under it. A bar that wraps to
        // more rows takes the rest from the frame too.
        if (has_menu != 0) if (windark.barHeight(hwnd)) |bar| {
            const one = w32.GetSystemMetricsForDpi(15, dpi) - 1; // SM_CYMENU
            if (bar > one) r.top -= bar - one;
        };
    }

    fn outerSize(hwnd: w32.HWND, size: geom.Size, scale: f32, no_caption: bool) [2]c_int {
        var r: w32.RECT = .{
            .right = @intFromFloat(@round(@as(f32, @floatFromInt(size.w)) * scale)),
            .bottom = @intFromFloat(@round(@as(f32, @floatFromInt(size.h)) * scale)),
        };
        frameAround(hwnd, &r);
        return .{ r.right - r.left, if (no_caption) r.bottom else r.bottom - r.top };
    }

    /// The place on the screen of a popup of `w` by `h` device pixels at
    /// the anchor `a` (screen device pixels): on the side of the anchor,
    /// on the other side when that side has no room in the work area
    /// `work`, and slid into the work area.
    pub fn placePopup(a: w32.RECT, w: c_int, h: c_int, side: plat.Popup.Side, off: w32.POINT, work: w32.RECT) w32.POINT {
        var x: c_int = undefined;
        var y: c_int = undefined;
        switch (side) {
            .below, .above => {
                x = a.left + off.x;
                const below = a.bottom + off.y;
                const above = a.top - off.y - h;
                const want_below = side == .below;
                y = if (want_below) (if (below + h > work.bottom and above >= work.top) above else below) else (if (above < work.top and below + h <= work.bottom) below else above);
            },
            .right, .left => {
                y = a.top + off.y;
                const right = a.right + off.x;
                const left = a.left - off.x - w;
                x = if (side == .right) (if (right + w > work.right and left >= work.left) left else right) else (if (left < work.left and right + w <= work.right) right else left);
            },
        }
        x = @max(@min(x, work.right - w), work.left);
        y = @max(@min(y, work.bottom - h), work.top);
        return .{ .x = x, .y = y };
    }

    /// The frame `r` of a window moved into the work area `work`, and made
    /// no larger than it. A frame that lies in the work area stays.
    pub fn fitWork(r: w32.RECT, work: w32.RECT) w32.RECT {
        const w = @min(r.right - r.left, work.right - work.left);
        const h = @min(r.bottom - r.top, work.bottom - work.top);
        const x = @max(@min(r.left, work.right - w), work.left);
        const y = @max(@min(r.top, work.bottom - h), work.top);
        return .{ .left = x, .top = y, .right = x + w, .bottom = y + h };
    }

    /// Keeps a window that nobody placed in the work area of its monitor.
    /// Windows places a new window for the size that it has then, and a
    /// larger size later can reach under the taskbar or past the screen
    /// (ztk#2597). A popup keeps the place at its anchor, and a fullscreen or
    /// maximized window keeps its own.
    fn fitInWork(rec: *WinRec) void {
        if (rec.placed or rec.popup != null or rec.fullscreen != null or winstate.zoomed(rec.hwnd, rec.zoom_wanted)) return;
        var r: w32.RECT = .{};
        if (w32.GetWindowRect(rec.hwnd, &r) == 0) return;
        var mi: w32.MONITORINFO = .{};
        if (w32.GetMonitorInfoW(w32.MonitorFromWindow(rec.hwnd, w32.MONITOR_DEFAULTTONEAREST), &mi) == 0) return;
        const f = fitWork(r, mi.rcWork);
        if (f.left == r.left and f.top == r.top and f.right == r.right and f.bottom == r.bottom) return;
        _ = w32.SetWindowPos(rec.hwnd, null, f.left, f.top, f.right - f.left, f.bottom - f.top, w32.SWP_NOZORDER | w32.SWP_NOACTIVATE);
    }

    /// The work area of the monitor at a point of the client area of a
    /// window, where `createPopup` places a popup.
    fn vPopupArea(ptr: *anyopaque, w: *Window, at: geom.Point) ?geom.Rect {
        const b: *Win32 = @ptrCast(@alignCast(ptr));
        const rec = b.recOf(w) orelse return null;
        const scale = w.scale;
        var org: w32.POINT = .{};
        if (w32.ClientToScreen(rec.hwnd, &org) == 0) return null;
        const pt: w32.POINT = .{
            .x = org.x + @as(c_int, @intFromFloat(@round(@as(f32, @floatFromInt(at.x)) * scale))),
            .y = org.y + @as(c_int, @intFromFloat(@round(@as(f32, @floatFromInt(at.y)) * scale))),
        };
        var mi: w32.MONITORINFO = .{};
        if (w32.GetMonitorInfoW(w32.MonitorFromPoint(pt, w32.MONITOR_DEFAULTTONEAREST), &mi) == 0) return null;
        const px = struct {
            fn f(v: c_int, sc: f32) i32 {
                return @intFromFloat(@floor(@as(f32, @floatFromInt(v)) / sc));
            }
        }.f;
        const r = mi.rcWork;
        return .{ .x = px(r.left - org.x, scale), .y = px(r.top - org.y, scale), .w = px(r.right - r.left, scale), .h = px(r.bottom - r.top, scale) };
    }

    /// Makes the popup window of a popover: owned by the window of its
    /// parent, with no activation and no button on the taskbar, the round
    /// corners and the shadow of the system, and the backdrop of its
    /// materials (Acrylic, #2414).
    fn createPopup(b: *Win32, opts: plat.WindowOptions, pop: plat.Popup) anyerror!*Window {
        const parent = b.recOf(pop.parent) orelse return error.NoParent;
        const scale = parent.win.scale;
        const dw: c_int = @intFromFloat(@round(@as(f32, @floatFromInt(opts.size.w)) * scale));
        const dh: c_int = @intFromFloat(@round(@as(f32, @floatFromInt(opts.size.h)) * scale));
        const px = struct {
            fn f(v: i32, sc: f32) c_int {
                return @intFromFloat(@round(@as(f32, @floatFromInt(v)) * sc));
            }
        }.f;
        var tl: w32.POINT = .{ .x = px(pop.anchor.x, scale), .y = px(pop.anchor.y, scale) };
        _ = w32.ClientToScreen(parent.hwnd, &tl);
        const a: w32.RECT = .{ .left = tl.x, .top = tl.y, .right = tl.x + px(@max(pop.anchor.w, 1), scale), .bottom = tl.y + px(@max(pop.anchor.h, 1), scale) };
        var mi: w32.MONITORINFO = .{};
        _ = w32.GetMonitorInfoW(w32.MonitorFromPoint(tl, w32.MONITOR_DEFAULTTONEAREST), &mi);
        const at = placePopup(a, dw, dh, pop.side, .{ .x = px(pop.offset.x, scale), .y = px(pop.offset.y, scale) }, mi.rcWork);
        var gpu: ?*d3d12.D3D12 = null;
        if (b.opts.renderer != .cpu) gpu = d3d12.D3D12.init(b.gpa, .{ .warp = b.opts.warp }) catch null;
        errdefer if (gpu) |g| g.deinit();
        const hwnd = w32.CreateWindowExW(w32.WS_EX_TOOLWINDOW | w32.WS_EX_NOACTIVATE, class_name, std.unicode.utf8ToUtf16LeStringLiteral(""), w32.WS_POPUP, at.x, at.y, dw, dh, parent.hwnd, null, b.inst, null) orelse return error.NoWindow;
        errdefer _ = w32.DestroyWindow(hwnd);
        if (gpu != null) _ = winstate.extendFrame(hwnd);
        _ = winstate.setRoundCorners(hwnd);
        if (parent.dark) _ = winstate.setDark(hwnd, true);
        const w = try b.gpa.create(Window);
        errdefer b.gpa.destroy(w);
        // The place of the popup in the client area of the parent, in logical pixels.
        var org: w32.POINT = .{};
        _ = w32.ClientToScreen(parent.hwnd, &org);
        w.* = .{ .size = opts.size, .scale = scale, .pos = .{
            .x = @intFromFloat(@round(@as(f32, @floatFromInt(at.x - org.x)) / scale)),
            .y = @intFromFloat(@round(@as(f32, @floatFromInt(at.y - org.y)) / scale)),
        } };
        const surf = try b.gpa.create(Surface);
        errdefer b.gpa.destroy(surf);
        surf.* = .{ .host = b, .hwnd = hwnd, .atlas = Atlas.init(b.gpa), .gpu = gpu, .composition = gpu != null };
        const rec = try b.gpa.create(WinRec);
        errdefer b.gpa.destroy(rec);
        rec.* = .{ .win = w, .hwnd = hwnd, .host = b, .surface = surf, .dark = parent.dark, .popup = .{ .parent = parent, .grab = pop.grab } };
        try b.windows.append(b.gpa, rec);
        _ = w32.SetWindowLongPtrW(hwnd, w32.GWLP_USERDATA, @bitCast(@intFromPtr(rec)));
        if (b.opts.visible) _ = w32.ShowWindow(hwnd, w32.SW_SHOWNOACTIVATE);
        // DWM draws the backdrop of an inactive window as a plain color:
        // the popup takes no activation, so it gets the look of an active
        // window, as the flyouts of WinUI have Acrylic.
        _ = w32.DefWindowProcW(hwnd, 0x0086, 1, 0); // WM_NCACTIVATE
        // A press outside the popup closes it: the popup gets the pointer.
        if (pop.grab) _ = w32.SetCapture(hwnd);
        return w;
    }

    /// Sends `close` for the popups of `parent` that take the pointer:
    /// the parent lost the focus, moved, or changed its size.
    fn closePopups(b: *Win32, parent: *WinRec) void {
        for (b.windows.items) |r| if (r.popup) |p| if (p.parent == parent and p.grab) b.push(.{ .close = .{ .window = r.win } });
    }

    fn vCreateWindow(ptr: *anyopaque, opts: plat.WindowOptions) anyerror!*Window {
        const b = self(ptr);
        if (opts.popup) |pop| return b.createPopup(opts, pop);
        const title = try std.unicode.utf8ToUtf16LeAllocZ(b.gpa, opts.title);
        defer b.gpa.free(title);
        // The GPU comes first: a window that D3D12 draws extends the frame
        // of DWM into its client area.
        var gpu: ?*d3d12.D3D12 = null;
        if (b.opts.renderer != .cpu) {
            gpu = d3d12.D3D12.init(b.gpa, .{ .warp = b.opts.warp }) catch |e| blk: {
                if (b.opts.renderer == .d3d12) return e;
                break :blk null;
            };
        }
        errdefer if (gpu) |g| g.deinit();
        const hwnd = w32.CreateWindowExW(0, class_name, title, w32.WS_OVERLAPPEDWINDOW, w32.CW_USEDEFAULT, w32.CW_USEDEFAULT, 200, 200, null, null, b.inst, null) orelse return error.NoWindow;
        errdefer _ = w32.DestroyWindow(hwnd);
        // A window that D3D12 draws keeps its redirection bitmap, where GDI
        // draws the menu bar; the frame under the client area shows the
        // backdrop where the bitmap and the swapchain are clear.
        if (gpu != null) _ = winstate.extendFrame(hwnd);
        // The title bar of the system in the scheme of the app.
        if (opts.dark) _ = winstate.setDark(hwnd, true);
        const scale = scaleOf(hwnd);
        const w = try b.gpa.create(Window);
        errdefer b.gpa.destroy(w);
        w.* = .{ .size = opts.size, .scale = scale };
        const surf = try b.gpa.create(Surface);
        errdefer b.gpa.destroy(surf);
        surf.* = .{ .host = b, .hwnd = hwnd, .atlas = Atlas.init(b.gpa), .gpu = gpu, .composition = gpu != null };
        const rec = try b.gpa.create(WinRec);
        errdefer b.gpa.destroy(rec);
        rec.* = .{ .win = w, .hwnd = hwnd, .host = b, .surface = surf, .dark = opts.dark };
        if (opts.dark) windark.setAppDark(hwnd, true);
        try b.windows.append(b.gpa, rec);
        if (b.default_icons.len > 0) setRecIcons(b, rec, b.default_icons);
        if (b.tsf) |*m| {
            const store = try tsf.Store.init(b.gpa, .{ .ctx = rec, .emit = onEmit });
            if (m.attach(store)) |_| {
                rec.store = store;
            } else |_| store.deinit();
        }
        _ = w32.SetWindowLongPtrW(hwnd, w32.GWLP_USERDATA, @bitCast(@intFromPtr(rec)));
        const outer = outerSize(hwnd, opts.size, scale, false);
        _ = w32.SetWindowPos(hwnd, null, 0, 0, outer[0], outer[1], w32.SWP_NOMOVE | w32.SWP_NOZORDER | w32.SWP_NOACTIVATE);
        fitInWork(rec);
        if (b.opts.visible) _ = w32.ShowWindow(hwnd, b.showMode(hwnd));
        return w;
    }

    fn destroy(b: *Win32, w: *Window) void {
        const rec = b.recOf(w) orelse return;
        if (rec.drop != null) windrop.disable(rec.hwnd);
        rec.drop = null;
        var i: usize = 0;
        while (i < b.queue.items.len) {
            if (b.queue.items[i].window() == w) _ = b.queue.orderedRemove(i) else i += 1;
        }
        for (b.windows.items, 0..) |r, k| if (r == rec) {
            _ = b.windows.orderedRemove(k);
            break;
        };
        _ = w32.SetWindowLongPtrW(rec.hwnd, w32.GWLP_USERDATA, 0);
        if (rec.store) |s| {
            if (b.tsf) |*m| {
                m.focus(s, rec.hwnd, false);
                m.detach(s);
            }
            s.deinit();
        }
        freeSurface(b, rec.surface);
        // DestroyWindow destroys the menu of a window, and the popups of the bar belong to their records.
        if (rec.bar) |bar| {
            _ = w32.SetMenu(rec.hwnd, null);
            b.menus.dropBar(bar);
        }
        _ = w32.DestroyWindow(rec.hwnd);
        if (b.access != null) winuia.disconnect(rec.hwnd);
        rec.thumbs.deinit();
        rec.icons.deinit();
        if (rec.caption) |*c| c.deinit(b.gpa);
        b.gpa.destroy(rec);
        b.gpa.destroy(w);
    }

    fn freeSurface(b: *Win32, s: *Surface) void {
        if (s.gpu) |g| {
            if (s.swap) |t| g.destroyTarget(t);
            g.deinit();
        }
        if (s.image) |im| b.gpa.free(im.pixels);
        if (s.prev) |im| b.gpa.free(im.pixels);
        b.gpa.free(s.rows);
        s.atlas.deinit();
        b.gpa.destroy(s);
    }

    fn vDestroyWindow(ptr: *anyopaque, w: *Window) void {
        destroy(self(ptr), w);
    }

    fn vSetTitle(ptr: *anyopaque, w: *Window, title: []const u8) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        const t = std.unicode.utf8ToUtf16LeAllocZ(b.gpa, title) catch return;
        defer b.gpa.free(t);
        _ = w32.SetWindowTextW(rec.hwnd, t);
    }

    /// `wm withdraw` hides the window, and `wm deiconify` shows it again.
    fn vSetVisible(ptr: *anyopaque, w: *Window, on: bool) void {
        const rec = self(ptr).recOf(w) orelse return;
        _ = w32.ShowWindow(rec.hwnd, if (on) self(ptr).showMode(rec.hwnd) else w32.SW_HIDE);
    }

    /// The command of ShowWindow for a new or mapped toplevel. When the
    /// foreground window is of another process, the system shows the
    /// window behind it but still gives it the focus of the thread, and
    /// the app would move its focus to a window that the user does not
    /// see. wish on Windows keeps its focus then (wm-attributes-1.4.0).
    /// That holds only while the app shows another window that has the
    /// focus to keep: a window with none, the first one or the one after
    /// `wm withdraw .`, gets SW_SHOW, as from Explorer or a console the
    /// launcher is in front and the system gives the app the foreground.
    fn showMode(b: *Win32, hwnd: w32.HWND) c_int {
        const fg = w32.GetForegroundWindow() orelse return w32.SW_SHOW;
        var pid: u32 = 0;
        _ = w32.GetWindowThreadProcessId(fg, &pid);
        if (pid == w32.GetCurrentProcessId()) return w32.SW_SHOW;
        for (b.windows.items) |r| {
            if (r.hwnd != hwnd and r.popup == null and w32.IsWindowVisible(r.hwnd) != 0) return w32.SW_SHOWNA;
        }
        return w32.SW_SHOW;
    }

    fn vRequestSize(ptr: *anyopaque, w: *Window, size: geom.Size) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        const outer = outerSize(rec.hwnd, size, w.scale, rec.noCaption());
        // A minimized window gets the size when it comes back, as in Tk.
        if (winstate.restoredRect(rec.hwnd)) |r| {
            _ = winstate.setRestoredRect(rec.hwnd, .{ .left = r.left, .top = r.top, .right = r.left + outer[0], .bottom = r.top + outer[1] });
            return;
        }
        // The window procedure gives the `resize` event from WM_SIZE.
        _ = w32.SetWindowPos(rec.hwnd, null, 0, 0, outer[0], outer[1], w32.SWP_NOMOVE | w32.SWP_NOZORDER | w32.SWP_NOACTIVATE);
        fitInWork(rec);
    }

    fn vSetMinSize(_: *anyopaque, _: *Window, _: geom.Size) void {}

    /// The places of the frame (`GetWindowRect`) and of the client area
    /// (`ClientToScreen`) of a window, in logical pixels: device pixels
    /// divided by the scale of the window.
    fn vWindowOrigin(ptr: *anyopaque, w: *Window) ?plat.Platform.WindowPlace {
        const rec = self(ptr).recOf(w) orelse return null;
        // A minimized window is at the place where it comes back, as in Tk.
        if (winstate.restoredRect(rec.hwnd)) |n| {
            var c: w32.RECT = .{};
            frameAround(rec.hwnd, &c);
            return .{ .frame = logicalPoint(w, n.left, n.top), .client = logicalPoint(w, n.left - c.left, n.top - c.top) };
        }
        var r: w32.RECT = .{};
        if (w32.GetWindowRect(rec.hwnd, &r) == 0) return null;
        var c: w32.POINT = .{ .x = 0, .y = 0 };
        if (w32.ClientToScreen(rec.hwnd, &c) == 0) return null;
        return .{ .frame = logicalPoint(w, r.left, r.top), .client = logicalPoint(w, c.x, c.y) };
    }

    /// Puts the right or the bottom edge of the frame of a window `off`
    /// logical pixels from the same edge of the main screen, in device
    /// pixels, so the client area keeps its place to the pixel when the
    /// frame grows.
    fn vPlaceCorner(ptr: *anyopaque, w: *Window, off: geom.Point, corner: [2]bool) void {
        const rec = self(ptr).recOf(w) orelse return;
        var r: w32.RECT = .{};
        if (winstate.restoredRect(rec.hwnd)) |n| r = n else if (w32.GetWindowRect(rec.hwnd, &r) == 0) return;
        const dx: c_int = @intFromFloat(@round(@as(f32, @floatFromInt(off.x)) * w.scale));
        const dy: c_int = @intFromFloat(@round(@as(f32, @floatFromInt(off.y)) * w.scale));
        const x = if (corner[0]) GetSystemMetrics(0) - (r.right - r.left) - dx else dx;
        const y = if (corner[1]) GetSystemMetrics(1) - (r.bottom - r.top) - dy else dy;
        if (x == r.left and y == r.top) return;
        if (winstate.setRestoredRect(rec.hwnd, .{ .left = x, .top = y, .right = x + r.right - r.left, .bottom = y + r.bottom - r.top })) return;
        _ = w32.SetWindowPos(rec.hwnd, null, x, y, 0, 0, w32.SWP_NOSIZE | w32.SWP_NOZORDER | w32.SWP_NOACTIVATE);
    }

    /// The size of the main screen in logical pixels: device pixels
    /// divided by the scale of the system.
    fn vScreenSize(_: *anyopaque) ?geom.Size {
        const w = GetSystemMetrics(0);
        const h = GetSystemMetrics(1);
        if (w <= 0 or h <= 0) return null;
        const scale = @as(f32, @floatFromInt(@max(GetDpiForSystem(), 96))) / 96;
        return .{ .w = @intFromFloat(@round(@as(f32, @floatFromInt(w)) / scale)), .h = @intFromFloat(@round(@as(f32, @floatFromInt(h)) / scale)) };
    }
    extern "user32" fn GetSystemMetrics(index: c_int) callconv(.winapi) c_int;
    extern "user32" fn GetDpiForSystem() callconv(.winapi) u32;

    /// Moves the frame of a window to a place in logical pixels, for
    /// `wm geometry +X+Y`. The size stays.
    fn vMoveWindow(ptr: *anyopaque, w: *Window, frame: geom.Point) void {
        const rec = self(ptr).recOf(w) orelse return;
        rec.placed = true;
        const x: c_int = @intFromFloat(@round(@as(f32, @floatFromInt(frame.x)) * w.scale));
        const y: c_int = @intFromFloat(@round(@as(f32, @floatFromInt(frame.y)) * w.scale));
        if (winstate.restoredRect(rec.hwnd)) |r| {
            _ = winstate.setRestoredRect(rec.hwnd, .{ .left = x, .top = y, .right = x + r.right - r.left, .bottom = y + r.bottom - r.top });
            return;
        }
        _ = w32.SetWindowPos(rec.hwnd, null, x, y, 0, 0, w32.SWP_NOSIZE | w32.SWP_NOZORDER | w32.SWP_NOACTIVATE);
    }

    fn spellOf(b: *Win32) *winspell.Spell {
        if (b.spell == null) b.spell = .{ .gpa = b.gpa };
        return &b.spell.?;
    }

    fn vSpellCheck(ptr: *anyopaque, lang: []const u8, text: []const u8, out: *std.ArrayListUnmanaged(plat.SpellRange)) void {
        spellOf(self(ptr)).check(lang, text, out);
    }

    fn vSpellSuggest(ptr: *anyopaque, lang: []const u8, word: []const u8, gpa: std.mem.Allocator) [][]u8 {
        return spellOf(self(ptr)).suggest(lang, word, gpa);
    }

    fn vSpellLearn(ptr: *anyopaque, lang: []const u8, word: []const u8, add: bool) void {
        spellOf(self(ptr)).learn(lang, word, add);
    }

    fn logicalPoint(w: *const Window, x: c_int, y: c_int) geom.Point {
        return .{
            .x = @intFromFloat(@round(@as(f32, @floatFromInt(x)) / w.scale)),
            .y = @intFromFloat(@round(@as(f32, @floatFromInt(y)) / w.scale)),
        };
    }

    fn vRequestFrame(ptr: *anyopaque, w: *Window) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        rec.frame_wanted = true;
        if (b.timer_armed) return;
        // The tick is one frame time after the last one, and not in the past.
        const wait_us: i64 = @max(b.last_frame_us + frame_us - host.nowUs(), 0);
        const due: i64 = -wait_us * 10;
        if (w32.SetWaitableTimer(b.timer, &due, 0, null, null, 0) != 0) b.timer_armed = true;
    }

    fn vWait(ptr: *anyopaque, timeout_us: ?i64) void {
        const b = self(ptr);
        if (b.queue.items.len > 0) return;
        const ms: w32.DWORD = if (timeout_us) |t| @intCast(@min(@divFloor(@max(t, 0) + 999, 1000), 0x7fffffff)) else w32.INFINITE;
        // The timer when it is armed, and the wake of another thread. A
        // set of the wake event ends the wait and resets it.
        var handles: [2]w32.HANDLE = undefined;
        var n: w32.DWORD = 0;
        if (b.timer_armed) {
            handles[n] = b.timer;
            n += 1;
        }
        if (b.wake_event) |e| {
            handles[n] = e;
            n += 1;
        }
        _ = w32.MsgWaitForMultipleObjectsEx(n, &handles, ms, w32.QS_ALLINPUT, w32.MWMO_INPUTAVAILABLE);
    }

    fn vWake(ptr: *anyopaque) void {
        if (self(ptr).wake_event) |e| _ = w32.SetEvent(e);
    }

    fn vPoll(ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void {
        const b = self(ptr);
        // The texts of the events of the last poll are done.
        b.freeTexts(&b.ime_texts_old);
        std.mem.swap(std.ArrayListUnmanaged([]u8), &b.ime_texts, &b.ime_texts_old);
        var msg: w32.MSG = .{};
        while (w32.PeekMessageW(&msg, null, 0, 0, w32.PM_REMOVE) != 0) {
            _ = w32.TranslateMessage(&msg);
            _ = w32.DispatchMessageW(&msg);
        }
        if (b.timer_armed and w32.WaitForSingleObject(b.timer, 0) == w32.WAIT_OBJECT_0) {
            b.timer_armed = false;
            const now = host.nowUs();
            b.last_frame_us = now;
            for (b.windows.items) |r| if (r.frame_wanted) {
                r.frame_wanted = false;
                b.push(.{ .frame = .{ .window = r.win, .time_us = now } });
            };
        }
        try out.appendSlice(gpa, b.queue.items);
        b.queue.clearRetainingCapacity();
    }

    fn vNowUs(_: *anyopaque) i64 {
        return host.nowUs();
    }

    fn vTarget(ptr: *anyopaque, w: *Window) Target {
        const b = self(ptr);
        const rec = b.recOf(w).?;
        return .{ .ctx = rec.surface, .draw = drawFrame };
    }

    /// The output that draws the frames of a window.
    pub fn outputName(b: *Win32, w: *Window) []const u8 {
        const rec = b.recOf(w) orelse return "none";
        return if (rec.surface.gpu != null) "direct3d12" else "cpu";
    }

    /// True when the swapchain of a window shows through a visual of
    /// DirectComposition, for the tests. Call it after a frame, with the
    /// render thread idle.
    pub fn composed(b: *Win32, w: *Window) bool {
        const rec = b.recOf(w) orelse return false;
        const s = rec.surface;
        const t = s.swap orelse return false;
        return s.composition and t.comp != null;
    }

    /// The cursor of the client area of a window, for the tests.
    pub fn cursorHandle(b: *Win32, w: *Window) ?w32.HCURSOR {
        const rec = b.recOf(w) orelse return null;
        return rec.cursor;
    }

    /// The window handle of a window, for the tests.
    pub fn hwndOf(b: *Win32, w: *Window) ?w32.HWND {
        const rec = b.recOf(w) orelse return null;
        return rec.hwnd;
    }

    fn vSetCursor(ptr: *anyopaque, w: *Window, shape: Cursor) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        const hand: ?wincursor.Hand = switch (shape) {
            .grab => .grab,
            .grabbing => .grabbing,
            else => null,
        };
        rec.cursor_hidden = shape == .none;
        if (rec.cursor_hidden) {
            if (rec.tracking) _ = w32.SetCursor(null);
            return;
        }
        rec.cursor = if (hand) |h| b.hands.get(b.gpa, h, wincursor.sizeFor(rec.win.scale)) orelse w32.LoadCursorW(null, cursorId(shape)) else w32.LoadCursorW(null, cursorId(shape));
        // The shape shows now when the pointer is over the window, and at the next WM_SETCURSOR otherwise.
        if (rec.tracking) _ = w32.SetCursor(rec.cursor);
    }

    /// The cursor of the system for a shape. Windows has no open and no
    /// closed hand: `grab` and `grabbing` come from wincursor.zig, and
    /// these two are their fallback when Windows refuses those.
    fn cursorId(shape: Cursor) usize {
        return switch (shape) {
            .default, .none => w32.IDC_ARROW,
            .pointer, .grab => w32.IDC_HAND,
            .text => w32.IDC_IBEAM,
            .wait => w32.IDC_WAIT,
            .progress => w32.IDC_APPSTARTING,
            .crosshair => w32.IDC_CROSS,
            .move, .grabbing => w32.IDC_SIZEALL,
            .not_allowed => w32.IDC_NO,
            .help => w32.IDC_HELP,
            .ew_resize => w32.IDC_SIZEWE,
            .ns_resize => w32.IDC_SIZENS,
            .nwse_resize => w32.IDC_SIZENWSE,
            .nesw_resize => w32.IDC_SIZENESW,
        };
    }

    // ---- Menus ----

    /// Builds the bar of each window whose bar is the menu `id` again.
    fn rebuildBars(b: *Win32, id: plat.MenuId) void {
        for (b.windows.items) |r| if (r.bar_id == id) b.attachBar(r, id);
    }

    /// Gives a window the bar of a menu, or no bar for 0. A new bar keeps
    /// the client size: the bar goes above the client area. A bar built
    /// again for a change of its menu keeps the frame, as in Tk: a bar
    /// that wraps to more rows makes the client area smaller, until the
    /// next size of the window.
    fn attachBar(b: *Win32, rec: *WinRec, id: plat.MenuId) void {
        const fresh = rec.bar_id != id;
        const old = rec.bar;
        // SetMenu gives WM_SIZE with the smaller client area, so the size to keep is the one from before.
        const keep = rec.win.size;
        const bar: ?w32.HMENU = if (id == 0) null else b.menus.makeBar(id) catch null;
        rec.bar_rebuild = !fresh;
        defer rec.bar_rebuild = false;
        _ = w32.SetMenu(rec.hwnd, bar);
        if (old) |h| b.menus.dropBar(h);
        rec.bar = bar;
        rec.bar_id = if (bar != null) id else 0;
        _ = w32.DrawMenuBar(rec.hwnd);
        if (!fresh) return;
        const outer = outerSize(rec.hwnd, keep, rec.win.scale, rec.noCaption());
        _ = w32.SetWindowPos(rec.hwnd, null, 0, 0, outer[0], outer[1], w32.SWP_NOMOVE | w32.SWP_NOZORDER | w32.SWP_NOACTIVATE);
    }

    fn vMenuSet(ptr: *anyopaque, menu: *const plat.Menu) void {
        const b = self(ptr);
        b.menus.set(menu) catch return;
        b.rebuildBars(menu.id);
    }

    fn vMenuEntrySet(ptr: *anyopaque, id: plat.MenuId, index: u32, entry: *const plat.MenuEntry) void {
        const b = self(ptr);
        b.menus.setEntry(id, index, entry) catch return;
        b.rebuildBars(id);
    }

    fn vMenuDrop(ptr: *anyopaque, id: plat.MenuId) void {
        self(ptr).menus.drop(id);
    }

    fn vSetMenuBar(ptr: *anyopaque, w: *Window, id: plat.MenuId) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        b.attachBar(rec, id);
    }

    /// Shows a menu at a point of the window. `TrackPopupMenuEx` runs the
    /// menu loop and returns after the menu closed. It cannot put an
    /// entry at the point, so the hint `entry` has no effect.
    fn vPostMenu(ptr: *anyopaque, w: *Window, id: plat.MenuId, at: geom.Point, _: i32) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        const h = b.menus.handleOf(id) orelse return;
        var p: w32.POINT = .{
            .x = @intFromFloat(@round(@as(f32, @floatFromInt(at.x)) * w.scale)),
            .y = @intFromFloat(@round(@as(f32, @floatFromInt(at.y)) * w.scale)),
        };
        _ = w32.ClientToScreen(rec.hwnd, &p);
        _ = w32.TrackPopupMenuEx(h, w32.TPM_RIGHTBUTTON, p.x, p.y, rec.hwnd, null);
    }

    fn vUnpostMenu(_: *anyopaque, _: plat.MenuId) void {
        // Windows has one menu loop at a time, and EndMenu ends it.
        _ = w32.EndMenu();
    }

    fn vSetMenuHandler(ptr: *anyopaque, h: plat.MenuHandler) void {
        self(ptr).menu_handler = h;
    }

    /// An `opening` or a `select` in the menu loop: a call of the handler
    /// of the core, or a queued event when the core gave no handler.
    fn menuNow(b: *Win32, rec: *WinRec, id: plat.MenuId, entry: i32, action: event.MenuAction) void {
        if (b.menu_handler) |h| {
            h.call(h.ctx, id, entry, action);
            return;
        }
        b.push(.{ .menu = .{ .window = rec.win, .menu = id, .entry = entry, .action = action } });
    }

    // ---- Tray ----

    fn vTrayCreate(ptr: *anyopaque, w: *Window, icon: plat.TrayIcon, _: bool, tooltip: []const u8) plat.TrayId {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return 0;
        return b.trays.create(rec.hwnd, icon, tooltip);
    }

    // Windows has no template icons, so `template` has no effect.
    fn vTraySet(ptr: *anyopaque, id: plat.TrayId, icon: plat.TrayIcon, _: bool, tooltip: []const u8, menu: plat.MenuId) void {
        self(ptr).trays.set(id, icon, tooltip, menu);
    }

    fn vTrayDrop(ptr: *anyopaque, id: plat.TrayId) void {
        self(ptr).trays.drop(id);
    }

    fn vTextSystem(ptr: *anyopaque) ?@import("../text/system.zig").System {
        const b = self(ptr);
        if (b.dwrite == null) b.dwrite = dwrite.DWrite.init(b.gpa);
        const d = b.dwrite orelse return null;
        return d.backend();
    }

    fn vTaskbarSet(ptr: *anyopaque, w: *Window, state: plat.Taskbar) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        rec.taskbar = state;
        b.taskbar.apply(rec.hwnd, state);
    }

    fn vAttention(ptr: *anyopaque, w: *Window, critical: bool) void {
        const rec = self(ptr).recOf(w) orelse return;
        wintaskbar.flash(rec.hwnd, critical);
    }

    fn vRecentAdd(_: *anyopaque, path: []const u8) bool {
        return winrecent.add(path);
    }

    fn vRecentClear(_: *anyopaque) void {
        winrecent.clear();
    }

    /// The share sheet of Windows (ztk#1005). Windows places the sheet
    /// itself, so the anchor has no use. With no window, the sheet
    /// belongs to the first window.
    fn vShareShow(ptr: *anyopaque, w: ?*Window, _: geom.Rect, items: plat.ShareItems) plat.ShareResult {
        const b = self(ptr);
        const rec = if (w) |win| b.recOf(win) else if (b.windows.items.len > 0) b.windows.items[0] else null;
        const r = rec orelse return .failed;
        const res = winshare.show(b.gpa, @ptrCast(r.hwnd), items, ptr, &onShared);
        if (res == .ok) b.share_window = w;
        return res;
    }

    fn onShared(ptr: *anyopaque, app: ?[]const u8) void {
        const b = self(ptr);
        const name = app orelse "";
        const n = @min(name.len, b.share_app.len);
        @memcpy(b.share_app[0..n], name[0..n]);
        b.push(.{ .shared = .{ .window = b.share_window, .status = if (app != null) .done else .cancelled, .service = b.share_app[0..n] } });
        b.share_window = null;
    }

    fn vHotkeyAdd(ptr: *anyopaque, w: *Window, m: event.Mods, sym: u32) plat.HotkeyId {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return 0;
        // The ids of an app are below 0xC000.
        if (b.hotkey_next >= 0xC000) return 0;
        const id = b.hotkey_next;
        if (!winhotkey.register(rec.hwnd, id, m, sym)) return 0;
        b.hotkeys.append(b.gpa, .{ .id = id, .hwnd = rec.hwnd }) catch {
            winhotkey.unregister(rec.hwnd, id);
            return 0;
        };
        b.hotkey_next += 1;
        return id;
    }

    fn vHotkeyRemove(ptr: *anyopaque, id: plat.HotkeyId) void {
        const b = self(ptr);
        for (b.hotkeys.items, 0..) |k, i| if (k.id == id) {
            winhotkey.unregister(k.hwnd, id);
            _ = b.hotkeys.orderedRemove(i);
            return;
        };
    }

    fn vDropTypes(ptr: *anyopaque, w: *Window, types: plat.DropTypes) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        if (!types.any()) {
            if (rec.drop != null) windrop.disable(rec.hwnd);
            rec.drop = null;
            return;
        }
        if (rec.drop) |t| {
            t.types = types;
            return;
        }
        rec.drop = windrop.enable(&b.gpa, rec.hwnd, &rec.win.scale, types, rec, dropSink);
    }

    /// A phase of a drag from the drop target: the strings get a copy
    /// that lives until the next poll.
    fn dropSink(ctx: *anyopaque, phase: event.DropPhase, x: f32, y: f32, files: [*]const u8, files_len: usize, text: [*]const u8, text_len: usize) callconv(.c) void {
        const rec: *WinRec = @ptrCast(@alignCast(ctx));
        const b = rec.host;
        const f = if (files_len > 0) b.keepText(files[0..files_len]) orelse return else "";
        const s = if (text_len > 0) b.keepText(text[0..text_len]) orelse return else "";
        b.push(.{ .drop = .{ .window = rec.win, .phase = phase, .x = x, .y = y, .files = f, .text = s } });
    }

    /// A message of the shell for a tray: the action in the low word of
    /// `lp`, the id in the high word, and the point of the pointer in `wp`.
    fn trayMessage(b: *Win32, rec: *WinRec, wp: w32.WPARAM, lp: w32.LPARAM) w32.LRESULT {
        const action: u16 = @bitCast(w32.loword(lp));
        const id: plat.TrayId = @as(u16, @bitCast(w32.hiword(lp)));
        const what: event.TrayAction = switch (action) {
            w32.NIN_SELECT, w32.NIN_KEYSELECT => .click,
            w32.WM_LBUTTONDBLCLK => .double,
            w32.WM_CONTEXTMENU => .menu,
            else => return 0,
        };
        b.push(.{ .tray = .{ .window = rec.win, .id = id, .action = what } });
        if (what != .menu) return 0;
        const t = b.trays.find(id) orelse return 0;
        const h = b.menus.handleOf(t.menu) orelse return 0;
        // The documentation of TrackPopupMenu asks for the foreground window
        // before the menu of a tray, and a message after it, so the menu
        // closes on a click outside it.
        _ = w32.SetForegroundWindow(rec.hwnd);
        const x: i32 = w32.loword(wp);
        const y: i32 = w32.hiword(wp);
        _ = w32.TrackPopupMenuEx(h, w32.TPM_RIGHTBUTTON, x, y, rec.hwnd, null);
        _ = w32.PostMessageW(rec.hwnd, w32.WM_NULL, 0, 0);
        return 0;
    }

    /// The tray of an id, for the tests.
    pub fn trayMenu(b: *Win32, id: plat.TrayId) ?plat.MenuId {
        const t = b.trays.find(id) orelse return null;
        return t.menu;
    }

    // ---- File dialogs ----

    fn vFileDialog(ptr: *anyopaque, gpa: std.mem.Allocator, opts: *const plat.FileDialog) ?plat.FileDialogResult {
        const b = self(ptr);
        const owner: ?w32.HWND = if (opts.parent) |p| (if (b.recOf(p)) |r| r.hwnd else null) else null;
        var d = windialog.configure(gpa, opts) catch return null;
        defer d.deinit();
        return windialog.show(&d, gpa, owner);
    }

    fn vColorDialog(ptr: *anyopaque, gpa: std.mem.Allocator, opts: *const plat.ColorDialog) ?geom.Color {
        const b = self(ptr);
        const owner: ?w32.HWND = if (opts.parent) |p| (if (b.recOf(p)) |r| r.hwnd else null) else null;
        return winbox.chooseColor(gpa, opts, owner);
    }

    fn vFontDialog(ptr: *anyopaque, gpa: std.mem.Allocator, opts: *const plat.FontDialog) ?plat.FontChoice {
        const b = self(ptr);
        const owner: ?w32.HWND = if (opts.parent) |p| (if (b.recOf(p)) |r| r.hwnd else null) else null;
        return winbox.chooseFont(gpa, opts, owner);
    }

    fn vMessageBox(ptr: *anyopaque, opts: *const plat.MessageBox) ?plat.MessageBox.Button {
        const b = self(ptr);
        const owner: ?w32.HWND = if (opts.parent) |p| (if (b.recOf(p)) |r| r.hwnd else null) else null;
        return winbox.messageBox(b.gpa, opts, owner);
    }

    fn vSetAccessTree(ptr: *anyopaque, hook: plat.AccessTree) void {
        self(ptr).access = hook;
    }

    fn vSetLiveResize(ptr: *anyopaque, hook: plat.LiveResize) void {
        self(ptr).live_resize = hook;
    }

    fn vAccessFocus(ptr: *anyopaque, w: *Window, id: u64) void {
        const b = self(ptr);
        const tree = b.access orelse return;
        const r = b.recOf(w) orelse return;
        winuia.focusChanged(b.gpa, r.hwnd, w, tree, id);
    }

    fn vAnnounce(ptr: *anyopaque, w: *Window, text: []const u8, politeness: plat.Politeness) void {
        const b = self(ptr);
        const tree = b.access orelse return;
        const r = b.recOf(w) orelse return;
        winuia.announce(b.gpa, r.hwnd, w, tree, text, politeness);
    }

    fn vSetWindowState(ptr: *anyopaque, w: *Window, s: plat.WindowState) void {
        const r = self(ptr).recOf(w) orelse return;
        if (r.fullscreen == null) winstate.setOverride(r.hwnd, s.override);
        winstate.setFullscreen(r.hwnd, s.fullscreen, &r.fullscreen);
        winstate.setTopmost(r.hwnd, s.topmost);
        winstate.setZoomed(r.hwnd, s.zoomed, &r.zoom_wanted);
    }

    fn vWindowZoomed(ptr: *anyopaque, w: *Window) bool {
        const r = self(ptr).recOf(w) orelse return false;
        return winstate.zoomed(r.hwnd, r.zoom_wanted);
    }

    fn vSetIconic(ptr: *anyopaque, w: *Window, on: bool) void {
        const r = self(ptr).recOf(w) orelse return;
        winstate.setIconic(r.hwnd, on, &r.iconic_wanted);
    }

    fn vWindowIconic(ptr: *anyopaque, w: *Window) bool {
        const r = self(ptr).recOf(w) orelse return false;
        return winstate.iconic(r.hwnd, r.iconic_wanted);
    }

    fn vReducedMotion(_: *anyopaque) bool {
        return winstate.reducedMotion();
    }

    fn vWheelLines(_: *anyopaque) ?f32 {
        return winstate.wheelLines();
    }

    /// The backdrop of the system for a material of a sheet. Windows has
    /// one backdrop for the whole window, under each hole of the frame:
    /// Mica for the materials of a window, and Acrylic for the materials
    /// of a menu, a popover, a tooltip, a HUD, and a sheet.
    pub fn backdropOf(m: @import("../scene.zig").Material) plat.Backdrop {
        return switch (m) {
            .none => .auto,
            .menu, .popover, .tooltip, .hud, .sheet, .selection => .acrylic,
            .window, .content, .sidebar, .titlebar, .header, .@"under-window", .@"under-page" => .mica,
        };
    }

    fn vHasMaterials(ptr: *anyopaque, w: *Window) bool {
        const r = self(ptr).recOf(w) orelse return false;
        return r.surface.composition;
    }

    /// Sets the backdrop of the window from the first material of the
    /// frame, and puts back the default when the frame has none. A call of
    /// DWM happens only on a change.
    fn vSetMaterials(ptr: *anyopaque, w: *Window, list: []const @import("../scene.zig").Backdrop) void {
        const r = self(ptr).recOf(w) orelse return;
        const want: ?plat.Backdrop = r.chosen_backdrop orelse if (list.len > 0) backdropOf(list[0].material) else null;
        if (std.meta.eql(want, r.material_backdrop)) return;
        _ = winstate.setBackdrop(r.hwnd, want orelse .auto);
        r.material_backdrop = want;
    }

    /// `ztk::titlebar`: the client area replaces the caption,
    /// and the bar has the height of the title bar of the system or the
    /// height that its widgets ask for, the larger. The buttons of the
    /// caption keep their room at the right, where the core leaves the
    /// frame clear. A negative height gives the caption back.
    fn vTitlebarArea(ptr: *anyopaque, w: *Window, area: plat.TitlebarArea) plat.TitlebarSlots {
        const b = self(ptr);
        const r = b.recOf(w) orelse return .{};
        const comp = r.surface.composition;
        if (area.height < 0) {
            if (r.caption) |*c| {
                c.deinit(b.gpa);
                r.caption = null;
                wincaption.frameChanged(r.hwnd, comp, 0);
            }
            return .{};
        }
        const sys = @as(f32, @floatFromInt(wincaption.systemHeight(r.hwnd))) / w.scale;
        const h = @max(sys, area.height);
        const first = r.caption == null;
        if (first) r.caption = .{ .height = h };
        const c = &r.caption.?;
        const changed = h != c.height;
        c.height = h;
        c.holes.clearRetainingCapacity();
        c.holes.appendSlice(b.gpa, area.holes) catch {};
        // A window with a menu bar keeps its caption, and the bar is a row
        // at the top of the client area.
        if (r.bar != null) return .{};
        if (first or (changed and !comp)) wincaption.frameChanged(r.hwnd, comp, @intFromFloat(@ceil(h * w.scale)));
        c.right = wincaption.buttonsWidth(r.hwnd, w.scale);
        return .{ .height = h, .right = c.right, .clear = true };
    }

    fn vWinBackdrop(ptr: *anyopaque, w: *Window, kind: plat.Backdrop) bool {
        const r = self(ptr).recOf(w) orelse return false;
        if (!winstate.setBackdrop(r.hwnd, kind)) return false;
        // auto gives the backdrop back to the materials of the theme.
        r.chosen_backdrop = if (kind == .auto) null else kind;
        r.material_backdrop = kind;
        return true;
    }

    fn vSetWindowDark(ptr: *anyopaque, w: *Window, dark: bool) void {
        const r = self(ptr).recOf(w) orelse return;
        _ = winstate.setDark(r.hwnd, dark);
        // The menus follow: the popups of the process and the bar.
        r.dark = dark;
        windark.setAppDark(r.hwnd, dark);
        if (r.bar != null) _ = w32.DrawMenuBar(r.hwnd);
    }

    /// `wm iconphoto`: the small and the big icon of the window, and with
    /// `default` the icons of each window made after it.
    fn vSetIcon(ptr: *anyopaque, w: *Window, icons: []const plat.TrayIcon, default: bool) void {
        const b = self(ptr);
        if (b.recOf(w)) |rec| setRecIcons(b, rec, icons);
        if (default) b.setDefaultIcons(icons) catch {};
    }

    fn setRecIcons(b: *Win32, rec: *WinRec, icons: []const plat.TrayIcon) void {
        const p = winicon.make(b.gpa, icons, w32.GetDpiForWindow(rec.hwnd));
        if (p.empty()) return;
        winicon.apply(rec.hwnd, p);
        // The window has the new icons, so the old ones can go.
        rec.icons.deinit();
        rec.icons = p;
    }

    fn setDefaultIcons(b: *Win32, icons: []const plat.TrayIcon) !void {
        const copy = try b.gpa.alloc(plat.TrayIcon, icons.len);
        var done: usize = 0;
        errdefer {
            for (copy[0..done]) |ic| b.gpa.free(ic.pixels);
            b.gpa.free(copy);
        }
        for (icons, copy) |ic, *c| {
            c.* = .{ .width = ic.width, .height = ic.height, .pixels = try b.gpa.dupe(u8, ic.pixels) };
            done += 1;
        }
        b.freeDefaultIcons();
        b.default_icons = copy;
    }

    fn freeDefaultIcons(b: *Win32) void {
        for (b.default_icons) |ic| b.gpa.free(ic.pixels);
        b.gpa.free(b.default_icons);
        b.default_icons = &.{};
    }

    fn vWinJumpTasks(ptr: *anyopaque, tasks: []const plat.JumpTask) bool {
        return winjump.set(self(ptr).gpa, tasks);
    }

    fn vWinFileAssoc(ptr: *anyopaque, assoc: plat.FileAssoc, remove: bool) bool {
        return winassoc.set(self(ptr).gpa, assoc, remove);
    }

    fn vWinThumbBar(ptr: *anyopaque, w: *Window, buttons: []const plat.ThumbButton) void {
        const b = self(ptr);
        const r = b.recOf(w) orelse return;
        r.thumbs.set(buttons[0..@min(buttons.len, plat.max_thumb_buttons)]);
        // Before the button exists the shell refuses, and the message of
        // the button applies the buttons.
        _ = wintaskbar.applyThumbs(&b.taskbar, r.hwnd, &r.thumbs);
    }

    fn vDragStart(ptr: *anyopaque, w: *Window, d: plat.DragData) plat.DragAction {
        const b = self(ptr);
        if (b.recOf(w) == null) return .none;
        return windrag.run(&b.gpa, d);
    }

    // ---- Appearance ----

    /// A color of the system by index of GetSysColor (ztk#2521).
    fn vSystemColor(_: *anyopaque, index: u8) ?geom.Color {
        return winstate.sysColor(index);
    }

    /// The dark mode from `AppsUseLightTheme` of the user (0 is dark), the
    /// accent from `DwmGetColorizationColor`, the color of the window
    /// frames, and the settings of accessibility (ztk#1226).
    fn vAppearance(_: *anyopaque) plat.Appearance {
        var light: u32 = 1;
        var size: u32 = @sizeOf(u32);
        const path = std.unicode.utf8ToUtf16LeStringLiteral("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize");
        const value = std.unicode.utf8ToUtf16LeStringLiteral("AppsUseLightTheme");
        if (w32.RegGetValueW(w32.HKEY_CURRENT_USER, path, value, w32.RRF_RT_REG_DWORD, null, &light, &size) != 0) light = 1;
        // A theme of high contrast sets its own colors, so its window
        // color gives the scheme.
        const contrast = winstate.highContrast();
        const dark = if (contrast) winstate.contrastDark() else light == 0;
        return .{
            .dark = dark,
            .accent = accentFill(dark),
            .font_scale = winstate.textScale(),
            .more_contrast = contrast,
            .contrast_colors = if (contrast) winstate.contrastColors() else null,
            .less_transparency = winstate.lessTransparency(),
            .reads = .{ .contrast = true, .transparency = true, .text_scale = true },
        };
    }

    /// The accent of the controls, as WinUI fills them: the shade Dark 1
    /// of the accent palette of the system in light mode, Light 2 in dark
    /// mode. The palette has eight RGBA entries: Light 3, Light 2, Light 1,
    /// the accent, Dark 1, Dark 2, Dark 3, and one more. With no palette,
    /// the colorization color of the DWM.
    fn accentFill(dark: bool) ?geom.Color {
        var pal: [32]u8 = undefined;
        var size: u32 = pal.len;
        const path = std.unicode.utf8ToUtf16LeStringLiteral("Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Accent");
        const value = std.unicode.utf8ToUtf16LeStringLiteral("AccentPalette");
        // RRF_RT_REG_BINARY
        if (w32.RegGetValueW(w32.HKEY_CURRENT_USER, path, value, 0x8, null, &pal, &size) == 0 and size >= 24) {
            const i: usize = if (dark) 1 * 4 else 4 * 4;
            return .{ .r = pal[i], .g = pal[i + 1], .b = pal[i + 2] };
        }
        var argb: u32 = 0;
        var opaque_blend: w32.BOOL = 0;
        if (w32.DwmGetColorizationColor(&argb, &opaque_blend) < 0) return null;
        return .{ .r = @truncate(argb >> 16), .g = @truncate(argb >> 8), .b = @truncate(argb) };
    }

    /// True for a WM_SETTINGCHANGE of a setting outside the appearance.
    /// Only a message with wParam 0 surely has a string in lParam: with
    /// an SPI_ code in wParam, lParam can be another value.
    pub fn settingIgnored(wp: w32.WPARAM, lp: w32.LPARAM) bool {
        if (wp != 0 or lp == 0) return false;
        const name = std.mem.span(@as([*:0]const u16, @ptrFromInt(@as(usize, @bitCast(lp)))));
        const L = std.unicode.utf8ToUtf16LeStringLiteral;
        for ([_][]const u16{ L("intl"), L("Environment"), L("Policy") }) |n| {
            if (std.mem.eql(u16, name, n)) return true;
        }
        return false;
    }

    fn vNativeLook(_: *anyopaque) ?[]const u8 {
        return "windows";
    }

    /// The appearance of the system, for the tests.
    pub fn appearanceNow(b: *Win32) plat.Appearance {
        return vAppearance(b);
    }

    // ---- Input method ----

    fn freeTexts(b: *Win32, list: *std.ArrayListUnmanaged([]u8)) void {
        for (list.items) |s| b.gpa.free(s);
        list.clearRetainingCapacity();
    }

    /// A copy of a text of the store that lives until one `poll` after the next.
    fn keepText(b: *Win32, text: []const u8) ?[]const u8 {
        const s = b.gpa.dupe(u8, text) catch return null;
        b.ime_texts.append(b.gpa, s) catch {
            b.gpa.free(s);
            return null;
        };
        return s;
    }

    /// The edits of a session of the input method, as events.
    fn onEmit(ctx: *anyopaque, actions: []const textdoc.Action) void {
        const rec: *WinRec = @ptrCast(@alignCast(ctx));
        const b = rec.host;
        for (actions) |act| switch (act) {
            .commit => |s| if (b.keepText(s)) |c| b.push(.{ .commit = .{ .window = rec.win, .text = c } }),
            .preedit => |p| if (b.keepText(p.text)) |c| b.push(.{ .preedit = .{ .window = rec.win, .text = c, .caret = p.caret } }),
            .delete => |n| b.push(.{ .delete_surrounding = .{ .window = rec.win, .before = n, .after = 0 } }),
            .move => |n| b.push(.{ .cursor_move = .{ .window = rec.win, .offset = n } }),
        };
    }

    /// The text of the focused widget around its cursor, for the store.
    fn vTextContext(ptr: *anyopaque, w: *Window, before: []const u8, after: []const u8) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        const store = rec.store orelse return;
        store.setContext(before, after) catch {};
    }

    /// The box of the insert cursor of the focused widget, so the
    /// candidate window of an input method shows at the caret.
    fn vTextCaret(ptr: *anyopaque, w: *Window, rect: geom.Rect) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        const store = rec.store orelse return;
        store.setCaret(rect);
    }

    fn vTextInput(ptr: *anyopaque, w: *Window, on: bool, rect: geom.Rect) void {
        const b = self(ptr);
        const rec = b.recOf(w) orelse return;
        const store = rec.store orelse return;
        if (b.tsf) |*m| {
            store.setRect(rec.hwnd, w.scale, rect);
            m.focus(store, rec.hwnd, on);
        }
    }

    /// The text store of a window, for the tests.
    pub fn storeOf(b: *Win32, w: *Window) ?*tsf.Store {
        const rec = b.recOf(w) orelse return null;
        return rec.store;
    }

    // ---- Clipboard ----

    /// Opens the clipboard for the first window. Another program can hold
    /// it for a moment, so the open tries again for up to 20 ms.
    fn openClipboard(b: *Win32) bool {
        if (b.windows.items.len == 0) return false;
        const hwnd = b.windows.items[0].hwnd;
        for (0..20) |_| {
            if (w32.OpenClipboard(hwnd) != 0) return true;
            host.sleepUs(1000);
        }
        return false;
    }

    fn isText(typ: []const u8) bool {
        return std.mem.eql(u8, typ, "STRING") or std.mem.eql(u8, typ, "UTF8_STRING");
    }

    /// Puts UTF-8 text on the clipboard as `CF_UNICODETEXT`, with each
    /// `\n` as `\r\n`, the line end of Windows text.
    fn vClipboardSet(ptr: *anyopaque, typ: []const u8, data: []const u8) void {
        const b = self(ptr);
        if (!isText(typ)) return;
        const wide = std.unicode.utf8ToUtf16LeAlloc(b.gpa, data) catch return;
        defer b.gpa.free(wide);
        var lines: usize = 0;
        for (wide) |u| {
            if (u == '\n') lines += 1;
        }
        const units = wide.len + lines + 1;
        const mem = w32.GlobalAlloc(w32.GMEM_MOVEABLE, units * 2) orelse return;
        const p: [*]u16 = @ptrCast(@alignCast(w32.GlobalLock(mem) orelse {
            _ = w32.GlobalFree(mem);
            return;
        }));
        var n: usize = 0;
        for (wide) |u| {
            if (u == '\n') {
                p[n] = '\r';
                n += 1;
            }
            p[n] = u;
            n += 1;
        }
        p[n] = 0;
        _ = w32.GlobalUnlock(mem);
        if (!b.openClipboard()) {
            _ = w32.GlobalFree(mem);
            return;
        }
        _ = w32.EmptyClipboard();
        // The clipboard owns the memory after a set that worked.
        if (w32.SetClipboardData(w32.CF_UNICODETEXT, mem) == null) _ = w32.GlobalFree(mem);
        _ = w32.CloseClipboard();
        b.own_seq = w32.GetClipboardSequenceNumber();
    }

    /// The text of the clipboard as UTF-8 with `\n` line ends, or null when
    /// the last set of the App is still the latest change.
    fn vClipboardGet(ptr: *anyopaque, gpa: std.mem.Allocator, typ: []const u8) ?[]u8 {
        const b = self(ptr);
        if (!isText(typ)) return null;
        if (b.own_seq != 0 and w32.GetClipboardSequenceNumber() == b.own_seq) return null;
        if (!b.openClipboard()) return null;
        defer _ = w32.CloseClipboard();
        const mem = w32.GetClipboardData(w32.CF_UNICODETEXT) orelse return null;
        const raw = w32.GlobalLock(mem) orelse return null;
        defer _ = w32.GlobalUnlock(mem);
        const all: [*]const u16 = @ptrCast(@alignCast(raw));
        const cap = w32.GlobalSize(mem) / 2;
        const len = std.mem.indexOfScalar(u16, all[0..cap], 0) orelse cap;
        const text = std.unicode.utf16LeToUtf8Alloc(gpa, all[0..len]) catch return null;
        var n: usize = 0;
        for (text, 0..) |ch, i| {
            if (ch == '\r' and i + 1 < text.len and text[i + 1] == '\n') continue;
            text[n] = ch;
            n += 1;
        }
        if (n == text.len) return text;
        defer gpa.free(text);
        return gpa.dupe(u8, text[0..n]) catch null;
    }

    // ---- Input ----

    /// The position of a pointer message in logical pixels.
    fn logical(w: *const Window, lp: w32.LPARAM) [2]f32 {
        return .{
            @as(f32, @floatFromInt(w32.loword(lp))) / w.scale,
            @as(f32, @floatFromInt(w32.hiword(lp))) / w.scale,
        };
    }

    /// The time of the current message in milliseconds on the clock of
    /// `host.nowUs`, as the latency of `ZTK_FRAME_STATS` and the other
    /// backends use it. `GetMessageTime` is on the tick count, which
    /// steps by about 15.6 ms and runs about 20 ms behind that clock: the
    /// age of the message on the tick count goes back from now.
    fn msgTime() u32 {
        return msgTimeAt(host.nowUs(), w32.GetTickCount(), @bitCast(w32.GetMessageTime()));
    }

    /// Queues a step of a pinch at `pt`, a point of the client area.
    fn pushPinch(b: *Win32, rec: *WinRec, phase: event.TouchPhase, scale: f32, pt: w32.POINT) void {
        const w = rec.win;
        b.push(.{ .pinch = .{
            .window = w,
            .phase = phase,
            .scale = scale,
            .x = @as(f32, @floatFromInt(pt.x)) / w.scale,
            .y = @as(f32, @floatFromInt(pt.y)) / w.scale,
            .mods = mods(rec),
            .time_ms = msgTime(),
        } });
    }

    /// Reads a pointer of a touch screen: `GetPointerTouchInfo`, or the
    /// stand-in of a test.
    pub var touch_info: *const fn (id: u32, info: *w32.POINTER_TOUCH_INFO) bool = systemTouchInfo;

    pub fn systemTouchInfo(id: u32, info: *w32.POINTER_TOUCH_INFO) bool {
        var kind: w32.DWORD = 0;
        if (w32.GetPointerType(id, &kind) == 0 or kind != w32.PT_TOUCH) return false;
        return w32.GetPointerTouchInfo(id, info) != 0;
    }

    /// The touch event of a pointer message of a finger. Gives false for a
    /// pointer that is no finger. A finger that hovers (an update with no
    /// contact) gives no event, and the message stops here too, so the
    /// system makes no mouse message from the finger.
    fn touch(b: *Win32, rec: *WinRec, msg: w32.UINT, id: u16) bool {
        var info: w32.POINTER_TOUCH_INFO = .{};
        if (!touch_info(id, &info)) return false;
        const flags = info.pointerInfo.pointerFlags;
        const phase: event.TouchPhase = switch (msg) {
            w32.WM_POINTERDOWN => .began,
            w32.WM_POINTERUPDATE => if (flags & w32.POINTER_FLAG_INCONTACT != 0) .moved else return true,
            w32.WM_POINTERUP => if (flags & w32.POINTER_FLAG_CANCELED != 0) .cancelled else .ended,
            else => .cancelled,
        };
        var pt = info.pointerInfo.ptPixelLocation;
        _ = w32.ScreenToClient(rec.hwnd, &pt);
        const w = rec.win;
        b.push(.{ .touch = .{
            .window = w,
            .id = id,
            .phase = phase,
            .x = @as(f32, @floatFromInt(pt.x)) / w.scale,
            .y = @as(f32, @floatFromInt(pt.y)) / w.scale,
            .pressure = if (info.touchMask & w32.TOUCH_MASK_PRESSURE != 0) @as(f32, @floatFromInt(info.pressure)) / 1024 else 1,
            .time_ms = msgTime(),
        } });
        return true;
    }

    fn down(vk: c_int) bool {
        return w32.GetKeyState(vk) < 0;
    }

    /// The modifier state when the current message was posted, with the
    /// bits of the X11 state field, and the buttons that are down.
    fn mods(rec: *const WinRec) Mods {
        return .{
            .shift = down(w32.VK_SHIFT),
            .lock = w32.GetKeyState(w32.VK_CAPITAL) & 1 != 0,
            .control = down(w32.VK_CONTROL),
            .mod1 = down(w32.VK_MENU),
            .mod4 = down(w32.VK_LWIN) or down(w32.VK_RWIN),
            .button1 = rec.buttons & 1 != 0,
            .button2 = rec.buttons & 2 != 0,
            .button3 = rec.buttons & 4 != 0,
        };
    }

    /// The button of a message: 1 left, 2 middle, 3 right, as in Tk, and
    /// 8 and 9 for the two side buttons, as X11 numbers them.
    fn buttonOf(msg: w32.UINT, wp: w32.WPARAM) u8 {
        return switch (msg) {
            w32.WM_LBUTTONDOWN, w32.WM_LBUTTONUP => 1,
            w32.WM_MBUTTONDOWN, w32.WM_MBUTTONUP => 2,
            w32.WM_RBUTTONDOWN, w32.WM_RBUTTONUP => 3,
            else => if ((wp >> 16) & 0xffff == 1) 8 else 9,
        };
    }

    fn isHigh(u: u16) bool {
        return u >= 0xD800 and u <= 0xDBFF;
    }

    fn isLow(u: u16) bool {
        return u >= 0xDC00 and u <= 0xDFFF;
    }

    /// Removes the character message that `TranslateMessage` posted for the
    /// key that is in dispatch, and joins a surrogate pair. Null: the key
    /// gives no character.
    /// With `remove` false the character stays in the queue, for the
    /// mnemonics of a menu bar in DefWindowProc.
    fn takeChar(hwnd: w32.HWND, sys: bool, remove: bool) ?u21 {
        const id = if (sys) w32.WM_SYSCHAR else w32.WM_CHAR;
        var m: w32.MSG = .{};
        if (w32.PeekMessageW(&m, hwnd, id, id, if (remove) w32.PM_REMOVE else 0) == 0) return null;
        const first: u16 = @intCast(m.wParam & 0xffff);
        if (!remove) return if (isHigh(first) or isLow(first)) null else first;
        if (!isHigh(first)) return if (isLow(first)) null else first;
        if (w32.PeekMessageW(&m, hwnd, id, id, w32.PM_REMOVE) == 0) return null;
        const second: u16 = @intCast(m.wParam & 0xffff);
        if (!isLow(second)) return null;
        return 0x10000 + ((@as(u21, first) - 0xD800) << 10) + (@as(u21, second) - 0xDC00);
    }

    fn pushKey(b: *Win32, rec: *WinRec, sym: u32, code: u32, pressed: bool, repeat: bool, cp: ?u21) void {
        var e: Event = .{ .key = .{ .window = rec.win, .keysym = sym, .keycode = code, .pressed = pressed, .repeat = repeat, .mods = mods(rec), .time_ms = msgTime() } };
        if (cp) |c| {
            const n = std.unicode.utf8Encode(c, e.key.text[0..4]) catch 0;
            e.key.text_len = @intCast(n);
        }
        b.push(e);
    }

    /// A key message. A press gets its character from the `WM_CHAR` that
    /// follows it, and its keysym from that character, or from the map of
    /// virtual keys for a key with no printable character. A release
    /// has the keysym of its press.
    fn key(b: *Win32, rec: *WinRec, msg: w32.UINT, wp: w32.WPARAM, lp: w32.LPARAM) void {
        const vk: u32 = @intCast(wp & 0xffff);
        const ulp: usize = @bitCast(lp);
        const scan: u32 = @intCast((ulp >> 16) & 0x1ff);
        // VK_PROCESSKEY: the input method has the key.
        if (vk == 0xE5) return;
        const pressed = msg == w32.WM_KEYDOWN or msg == w32.WM_SYSKEYDOWN;
        if (!pressed) {
            const sym = b.down_syms[scan];
            b.down_syms[scan] = 0;
            const s = if (sym != 0) sym else winkeys.keysym(vk, ulp & (1 << 24) != 0, false) orelse return;
            b.pushKey(rec, s, vk, false, false, null);
            return;
        }
        const repeat = (ulp >> 30) & 1 != 0;
        // With a menu bar, an Alt character stays for DefWindowProc, which opens the menu of its mnemonic.
        const keep = msg == w32.WM_SYSKEYDOWN and rec.bar != null;
        const cp = takeChar(rec.hwnd, msg == w32.WM_SYSKEYDOWN, !keep);
        const m = mods(rec);
        var sym: u32 = 0;
        if (cp) |c| if (c >= 0x20 and c != 0x7f and !winkeys.mapFirst(vk)) {
            sym = keysym_mod.fromCodepoint(c);
        };
        if (sym == 0) sym = winkeys.keysym(vk, ulp & (1 << 24) != 0, m.shift != m.lock) orelse 0;
        if (sym == 0 and cp == null) return;
        if (sym == 0) sym = keysym_mod.fromCodepoint(cp.?);
        b.down_syms[scan] = sym;
        b.pushKey(rec, sym, vk, true, repeat, cp);
    }

    /// A character with no key message: a press and a release of its keysym.
    fn charOnly(b: *Win32, rec: *WinRec, unit: u16) void {
        if (isHigh(unit)) {
            b.high_surrogate = unit;
            return;
        }
        var cp: u21 = unit;
        if (isLow(unit)) {
            if (b.high_surrogate == 0) return;
            cp = 0x10000 + ((@as(u21, b.high_surrogate) - 0xD800) << 10) + (@as(u21, unit) - 0xDC00);
        }
        b.high_surrogate = 0;
        const sym = keysym_mod.fromCodepoint(cp);
        b.pushKey(rec, sym, 0, true, false, cp);
        b.pushKey(rec, sym, 0, false, false, null);
    }

    // ---- The window procedure ----

    fn wndProc(hwnd: w32.HWND, msg: w32.UINT, wp: w32.WPARAM, lp: w32.LPARAM) callconv(.winapi) w32.LRESULT {
        const raw = w32.GetWindowLongPtrW(hwnd, w32.GWLP_USERDATA);
        if (raw == 0) return w32.DefWindowProcW(hwnd, msg, wp, lp);
        const rec: *WinRec = @ptrFromInt(@as(usize, @bitCast(raw)));
        return rec.host.message(rec, msg, wp, lp);
    }

    fn message(b: *Win32, rec: *WinRec, msg: w32.UINT, wp: w32.WPARAM, lp: w32.LPARAM) w32.LRESULT {
        const w = rec.win;
        if (msg == wintray.callback_msg) return b.trayMessage(rec, wp, lp);
        if (windark.handle(rec.hwnd, rec.dark, msg, wp, lp)) |r| return r;
        if (rec.noCaption()) {
            // DWM first, for the buttons of the caption (wincaption.zig).
            var res: w32.LRESULT = 0;
            if (wincaption.dwmFirst(rec.hwnd, msg, wp, lp, &res)) return res;
            if (msg == wincaption.WM_NCCALCSIZE and wp != 0) return wincaption.calcSize(rec.hwnd, wp, lp);
            if (msg == wincaption.WM_NCHITTEST) return wincaption.hitTest(rec.hwnd, &rec.caption.?, w.scale, lp);
            if (msg == wincaption.WM_NCLBUTTONDOWN and wincaption.press(rec.hwnd, &rec.caption.?, @intCast(wp))) return 0;
            if (rec.caption.?.press != 0) {
                if (msg == w32.WM_LBUTTONUP) {
                    wincaption.release(rec.hwnd, &rec.caption.?);
                    return 0;
                }
                if (msg == wincaption.WM_CAPTURECHANGED) rec.caption.?.press = 0;
            }
            // The buttons of DWM change their bounds when the window first
            // shows: a resize makes the core ask for the room again.
            if (msg == wincaption.WM_WINDOWPOSCHANGED and wincaption.buttonsWidth(rec.hwnd, w.scale) != rec.caption.?.right)
                b.push(.{ .resize = .{ .window = w, .size = w.size } });
        }
        if (msg == b.taskbar.button_created and msg != 0) {
            b.taskbar.apply(rec.hwnd, rec.taskbar);
            // A new button, also after Explorer starts again, gets the
            // buttons of the thumbnail again.
            rec.thumbs.added = false;
            _ = wintaskbar.applyThumbs(&b.taskbar, rec.hwnd, &rec.thumbs);
            return 0;
        }
        // WM_COMMAND with THBN_CLICKED: a button of the thumbnail.
        if (msg == 0x0111 and (wp >> 16) & 0xffff == wintaskbar.THBN_CLICKED) {
            b.push(.{ .thumb = .{ .window = rec.win, .index = @intCast(wp & 0xffff) } });
            return 0;
        }
        // UI Automation asks for the provider of the window.
        if (msg == winuia.WM_GETOBJECT and @as(i32, @truncate(lp)) == winuia.root_object_id) {
            if (b.access) |tree| return winuia.getObject(b.gpa, rec.hwnd, rec.win, tree, wp, lp);
        }
        // The action of a node that a tool of UI Automation asked for.
        if (msg == winuia.act_msg) {
            if (b.access) |tree| if (tree.act) |act| {
                _ = act(tree.ctx, rec.win, @bitCast(@as(isize, lp)));
            };
            return 0;
        }
        if (msg == winhotkey.WM_HOTKEY) {
            b.push(.{ .hotkey = .{ .window = rec.win, .id = @intCast(wp) } });
            return 0;
        }
        if (msg == b.trays.taskbar_created and msg != 0) {
            b.trays.addAll();
            return 0;
        }
        switch (msg) {
            w32.WM_SIZE => {
                if (rec.popup == null) b.closePopups(rec);
                const pw: u16 = @bitCast(w32.loword(lp));
                const ph: u16 = @bitCast(w32.hiword(lp));
                // A minimized window has a client size of 0.
                if (pw == 0 or ph == 0) return 0;
                const size: geom.Size = .{
                    .w = @intFromFloat(@round(@as(f32, @floatFromInt(pw)) / w.scale)),
                    .h = @intFromFloat(@round(@as(f32, @floatFromInt(ph)) / w.scale)),
                };
                if (size.w != w.size.w or size.h != w.size.h) {
                    w.size = size;
                    // During a drag of the edge the modal loop of the
                    // system runs, and the loop of ztk waits until the
                    // mouse goes up. The hook of the core handles the
                    // resize and draws the window here, at the new size,
                    // and the frame shows before this message returns:
                    // the draw resizes the swapchain in the same frame
                    // (`drawFrame`), so no frame shows stretched or at
                    // the old size. It queues no event, or after the drag
                    // the loop of ztk handles the old sizes of the drag
                    // and draws a frame at one of them.
                    if (rec.sizing and !rec.live_drawing) if (b.live_resize) |hook| {
                        rec.live_drawing = true;
                        defer rec.live_drawing = false;
                        hook.call(hook.ctx, w, size);
                        return 0;
                    };
                    b.push(.{ .resize = .{ .window = w, .size = size, .by_bar = rec.bar_rebuild } });
                }
                return 0;
            },
            w32.WM_ENTERSIZEMOVE => {
                rec.sizing = true;
                // The loop of ztk waits during the modal loop: a timer of
                // the window runs the posted work of the core and its
                // frame (`LiveResize.tick`), so a web view gets its new
                // frames during the drag.
                if (b.live_resize) |hook| if (hook.tick != null) {
                    _ = w32.SetTimer(rec.hwnd, live_timer, live_tick_ms, null);
                };
                return 0;
            },
            w32.WM_EXITSIZEMOVE => {
                rec.sizing = false;
                // The person moved or sized the window: it stays where they put it.
                rec.placed = true;
                _ = w32.KillTimer(rec.hwnd, live_timer);
                return 0;
            },
            w32.WM_TIMER => {
                if (wp == pinch_timer) {
                    _ = w32.KillTimer(rec.hwnd, pinch_timer);
                    if (rec.pinch) |s| {
                        rec.pinch = null;
                        var pt: w32.POINT = .{};
                        _ = w32.GetCursorPos(&pt);
                        _ = w32.ScreenToClient(rec.hwnd, &pt);
                        b.pushPinch(rec, .ended, s, pt);
                    }
                    return 0;
                }
                if (wp != live_timer) return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
                if (rec.sizing and !rec.live_drawing) if (b.live_resize) |hook| if (hook.tick) |tick| {
                    rec.live_drawing = true;
                    defer rec.live_drawing = false;
                    tick(hook.ctx, w);
                };
                return 0;
            },
            w32.WM_DPICHANGED => {
                const dpi: u16 = @bitCast(w32.loword(wp));
                w.scale = @as(f32, @floatFromInt(dpi)) / 96.0;
                b.push(.{ .scale = .{ .window = w, .scale = w.scale } });
                const r: *const w32.RECT = @ptrFromInt(@as(usize, @bitCast(lp)));
                _ = w32.SetWindowPos(rec.hwnd, null, r.left, r.top, r.right - r.left, r.bottom - r.top, w32.SWP_NOZORDER | w32.SWP_NOACTIVATE);
                return 0;
            },
            w32.WM_CLOSE => {
                // The App handles the close event, so the window stays.
                b.push(.{ .close = .{ .window = w } });
                return 0;
            },
            // A popup of a popover takes no activation, and a grab ends
            // when another window takes the pointer. A move or the loss of
            // the focus of the parent closes the popups that grab (#2414).
            w32.WM_MOUSEACTIVATE => if (rec.popup != null) return w32.MA_NOACTIVATE else return w32.DefWindowProcW(rec.hwnd, msg, wp, lp),
            w32.WM_CAPTURECHANGED => {
                if (rec.popup) |p| if (p.grab and lp != @as(w32.LPARAM, @bitCast(@intFromPtr(rec.hwnd)))) b.push(.{ .close = .{ .window = w } });
                return 0;
            },
            w32.WM_ACTIVATE => {
                if (wp & 0xffff == 0) b.closePopups(rec);
                return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
            },
            w32.WM_MOVE => {
                if (rec.popup == null) b.closePopups(rec);
                return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
            },
            w32.WM_SETFOCUS => {
                b.push(.{ .focus = .{ .window = w, .focused = true } });
                return 0;
            },
            w32.WM_KILLFOCUS => {
                b.push(.{ .focus = .{ .window = w, .focused = false } });
                return 0;
            },
            w32.WM_MOUSEMOVE => {
                if (!rec.tracking) {
                    var tme: w32.TRACKMOUSEEVENT = .{ .dwFlags = w32.TME_LEAVE, .hwndTrack = rec.hwnd };
                    if (w32.TrackMouseEvent(&tme) != 0) rec.tracking = true;
                }
                const p = logical(w, lp);
                b.push(.{ .motion = .{ .window = w, .x = p[0], .y = p[1], .mods = mods(rec), .time_ms = msgTime() } });
                w.feedPointer(p[0], p[1]);
                return 0;
            },
            w32.WM_MOUSELEAVE => {
                rec.tracking = false;
                b.push(.{ .leave = .{ .window = w } });
                return 0;
            },
            w32.WM_LBUTTONDOWN, w32.WM_LBUTTONUP, w32.WM_MBUTTONDOWN, w32.WM_MBUTTONUP, w32.WM_RBUTTONDOWN, w32.WM_RBUTTONUP, w32.WM_XBUTTONDOWN, w32.WM_XBUTTONUP => {
                const button = buttonOf(msg, wp);
                const pressed = msg == w32.WM_LBUTTONDOWN or msg == w32.WM_MBUTTONDOWN or msg == w32.WM_RBUTTONDOWN or msg == w32.WM_XBUTTONDOWN;
                const p = logical(w, lp);
                // A press outside a popup that grabs closes it (#2414).
                if (rec.popup) |pp| if (pp.grab and pressed and (p[0] < 0 or p[1] < 0 or p[0] >= @as(f32, @floatFromInt(w.size.w)) or p[1] >= @as(f32, @floatFromInt(w.size.h)))) {
                    _ = w32.ReleaseCapture();
                    return 0;
                };
                // The mods have the buttons that were down before this event.
                b.push(.{ .button = .{ .window = w, .button = button, .pressed = pressed, .x = p[0], .y = p[1], .mods = mods(rec), .time_ms = msgTime() } });
                if (button <= 5) {
                    const bit: u8 = @as(u8, 1) << @intCast(button - 1);
                    if (pressed) rec.buttons |= bit else rec.buttons &= ~bit;
                }
                // The window keeps the pointer while a button is down, also outside it.
                if (pressed) _ = w32.SetCapture(rec.hwnd) else if (rec.buttons == 0) _ = w32.ReleaseCapture();
                return if (msg == w32.WM_XBUTTONDOWN or msg == w32.WM_XBUTTONUP) 1 else 0;
            },
            w32.WM_MOUSEWHEEL, w32.WM_MOUSEHWHEEL => {
                // The position of a wheel message is on the screen.
                var pt: w32.POINT = .{ .x = w32.loword(lp), .y = w32.hiword(lp) };
                _ = w32.ScreenToClient(rec.hwnd, &pt);
                const raw = w32.hiword(wp);
                const now = msgTime();
                // A precision touchpad gives deltas that are not whole
                // steps of 120, as Chromium reads them: those scroll by
                // pixels, 100 for each 120 as a browser counts them.
                if (@rem(raw, w32.WHEEL_DELTA) != 0) rec.fine_ms = now;
                const fine = if (rec.fine_ms) |t| now -% t < 250 else false;
                // A pinch of a precision touchpad comes as a wheel with
                // MK_CONTROL and fine steps, or with no Ctrl key down; a
                // wheel of a mouse with Ctrl gives whole steps of 120.
                if (msg == w32.WM_MOUSEWHEEL and wp & w32.MK_CONTROL != 0 and (@rem(raw, w32.WHEEL_DELTA) != 0 or !down(w32.VK_CONTROL))) {
                    if (rec.pinch == null) {
                        rec.pinch = 1;
                        b.pushPinch(rec, .began, 1, pt);
                    }
                    rec.pinch = rec.pinch.? * @exp(@as(f32, @floatFromInt(raw)) / pinch_k);
                    b.pushPinch(rec, .moved, rec.pinch.?, pt);
                    _ = w32.SetTimer(rec.hwnd, pinch_timer, pinch_end_ms, null);
                    return 0;
                }
                const steps = @as(f32, @floatFromInt(raw)) / w32.WHEEL_DELTA;
                const amount = if (fine) steps * 100 else steps;
                // A scroll event has down and right positive.
                const vertical = msg == w32.WM_MOUSEWHEEL;
                b.push(.{ .scroll = .{
                    .window = w,
                    .dx = if (vertical) 0 else amount,
                    .dy = if (vertical) -amount else 0,
                    .x = @as(f32, @floatFromInt(pt.x)) / w.scale,
                    .y = @as(f32, @floatFromInt(pt.y)) / w.scale,
                    .mods = mods(rec),
                    .time_ms = now,
                    .pixels = fine,
                } });
                return 0;
            },
            w32.WM_POINTERDOWN, w32.WM_POINTERUPDATE, w32.WM_POINTERUP, w32.WM_POINTERCAPTURECHANGED => {
                // A finger on a touch screen gives the touch events of the
                // core, which makes the pointer, the tap, the pan with its
                // glide, and the pinch (#2416). A mouse, a pen, or a
                // touchpad goes on to the mouse messages of the system.
                if (b.touch(rec, msg, @truncate(wp))) return 0;
                return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
            },
            w32.WM_GESTURE => {
                // The zoom of two fingers on a touch screen (#2422). The
                // system sends it only for the fingers whose pointer
                // messages reach DefWindowProc; the core makes the pinch
                // of the touch events of WM_POINTER (#2416).
                var gi: w32.GESTUREINFO = .{};
                const h: ?*anyopaque = @ptrFromInt(@as(usize, @bitCast(lp)));
                if (w32.GetGestureInfo(h, &gi) == 0 or gi.dwID != w32.GID_ZOOM) return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
                _ = w32.CloseGestureInfoHandle(h);
                var pt: w32.POINT = .{ .x = gi.x, .y = gi.y };
                _ = w32.ScreenToClient(rec.hwnd, &pt);
                const d: f32 = @floatFromInt(@as(u32, @truncate(gi.ullArguments)));
                if (gi.dwFlags & w32.GF_BEGIN != 0) {
                    rec.zoom_d0 = @max(d, 1);
                    rec.pinch = 1;
                    b.pushPinch(rec, .began, 1, pt);
                    return 0;
                }
                const s = d / rec.zoom_d0;
                if (gi.dwFlags & w32.GF_END != 0) {
                    rec.pinch = null;
                    b.pushPinch(rec, .ended, s, pt);
                } else {
                    rec.pinch = s;
                    b.pushPinch(rec, .moved, s, pt);
                }
                return 0;
            },
            w32.WM_KEYDOWN, w32.WM_SYSKEYDOWN, w32.WM_KEYUP, w32.WM_SYSKEYUP => {
                b.key(rec, msg, wp, lp);
                // Alt+F4 goes on to DefWindowProc, which sends WM_CLOSE. Alt and F10
                // alone open the system menu there, so the other keys stop here.
                if ((msg == w32.WM_SYSKEYDOWN or msg == w32.WM_SYSKEYUP) and wp == 0x73) return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
                // With a menu bar, Alt and F10 go on too, so they open the bar.
                if ((msg == w32.WM_SYSKEYDOWN or msg == w32.WM_SYSKEYUP) and rec.bar != null) return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
                return 0;
            },
            w32.WM_CHAR, w32.WM_SYSCHAR => {
                // The mnemonic of a menu bar: the key event of the press already went to the core.
                if (msg == w32.WM_SYSCHAR and rec.bar != null) return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
                // A character with no key message before it, such as one that SendInput gives.
                b.charOnly(rec, @intCast(wp & 0xffff));
                return 0;
            },
            w32.WM_SETCURSOR => {
                if (w32.loword(lp) == w32.HTCLIENT) {
                    _ = w32.SetCursor(if (rec.cursor_hidden) null else rec.cursor orelse w32.LoadCursorW(null, w32.IDC_ARROW));
                    return 1;
                }
                return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
            },
            w32.WM_SETTINGCHANGE => {
                // The dark mode of the apps and the transparency effects
                // change with "ImmersiveColorSet", less motion with
                // SPI_SETCLIENTAREAANIMATION, high contrast with
                // SPI_SETHIGHCONTRAST, and the text size with other
                // names. The core compares each value, so a change reads
                // them all. The locale, the environment, and the policies
                // change no setting of the appearance.
                if (!settingIgnored(wp, lp)) b.push(.{ .appearance = .{ .window = w } });
                return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
            },
            w32.WM_SYSCOLORCHANGE, w32.WM_THEMECHANGED => {
                // A change from one contrast theme to another, such as
                // Desert to Dusk, changes the system colors.
                b.push(.{ .appearance = .{ .window = w } });
                return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
            },
            w32.WM_DWMCOLORIZATIONCOLORCHANGED => {
                b.push(.{ .appearance = .{ .window = w } });
                return 0;
            },
            w32.WM_INITMENUPOPUP => {
                // The high word is 1 for the system menu of the window, which ztk does not own.
                if (w32.hiword(lp) != 0) return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
                const id = b.menus.idOf(wp) orelse return 0;
                b.menuNow(rec, id, -1, .opening);
                return 0;
            },
            w32.WM_MENUSELECT => {
                const flags: u16 = @bitCast(w32.hiword(wp));
                const item: u16 = @bitCast(w32.loword(wp));
                if (lp == 0 or flags & w32.MF_SYSMENU != 0) return w32.DefWindowProcW(rec.hwnd, msg, wp, lp);
                const id = b.menus.idOf(@bitCast(lp)) orelse return 0;
                // A cascade gives its position, and another item its ID, the index plus 1.
                const entry: i32 = if (flags & w32.MF_POPUP != 0) item else @as(i32, item) - 1;
                b.menuNow(rec, id, entry, .select);
                return 0;
            },
            w32.WM_MENUCOMMAND => {
                const id = b.menus.idOf(@bitCast(lp)) orelse return 0;
                b.push(.{ .menu = .{ .window = w, .menu = id, .entry = @intCast(wp), .action = .invoke } });
                return 0;
            },
            w32.WM_UNINITMENUPOPUP => {
                const id = b.menus.idOf(wp) orelse return 0;
                b.push(.{ .menu = .{ .window = w, .menu = id, .entry = -1, .action = .closed } });
                return 0;
            },
            w32.WM_ERASEBKGND => return 1,
            w32.WM_PAINT => {
                // The compositor keeps the last frame, so a paint needs no
                // draw. Under a swapchain of DirectComposition, the redirection
                // bitmap gets alpha 0, so the system backdrop shows there.
                if (rec.surface.gpu != null) winstate.paintClear(rec.hwnd) else _ = w32.ValidateRect(rec.hwnd, null);
                return 0;
            },
            else => return w32.DefWindowProcW(rec.hwnd, msg, wp, lp),
        }
    }

    // ---- The target, on the render thread ----

    fn drawFrame(ctx: *anyopaque, frame: *const Frame) anyerror!void {
        const s: *Surface = @ptrCast(@alignCast(ctx));
        for (frame.patches.items) |p| try s.atlas.applyPatch(p);
        const scene = &frame.scene;
        if (scene.width == 0 or scene.height == 0) return;
        if (s.gpu) |g| {
            if (s.swap) |t| {
                if (t.width != scene.width or t.height != scene.height) try g.resizeSwapchain(t, scene.width, scene.height);
            } else s.swap = g.createSwapchain(s.hwnd, scene.width, scene.height, s.composition) catch |e| blk: {
                // With no DirectComposition, a swapchain of the window
                // draws with no alpha: the backdrop of the system is hidden.
                if (!s.composition) return e;
                s.composition = false;
                break :blk try g.createSwapchain(s.hwnd, scene.width, scene.height, false);
            };
            g.setTarget(s.swap.?);
            g.syncExternals(&s.atlas);
            try g.draw(scene, &s.atlas);
            try g.present(s.swap.?);
            _ = s.host.gpu_frames.fetchAdd(1, .monotonic);
            return;
        }
        try drawCpu(s, scene);
        _ = s.host.cpu_frames.fetchAdd(1, .monotonic);
    }

    fn drawCpu(s: *Surface, scene: *const @import("../scene.zig").Scene) !void {
        const gpa = s.host.gpa;
        const need = @as(usize, scene.width) * scene.height * 4;
        const fresh = s.image == null or s.image.?.width != scene.width or s.image.?.height != scene.height;
        if (fresh) {
            if (s.image) |im| gpa.free(im.pixels);
            if (s.prev) |im| gpa.free(im.pixels);
            s.image = null;
            s.prev = null;
            s.image = .{ .width = scene.width, .height = scene.height, .pixels = try gpa.alloc(u8, need) };
            s.prev = .{ .width = scene.width, .height = scene.height, .pixels = try gpa.alloc(u8, need) };
            gpa.free(s.rows);
            s.rows = &.{};
            s.rows = try gpa.alloc(u8, need);
        }
        // The new frame goes into `prev`, and the two swap, so `prev` keeps the last frame.
        std.mem.swap(Image, &s.image.?, &s.prev.?);
        const img = &s.image.?;
        cpu.render(scene, &s.atlas, img);
        var ranges_buf: [max_ranges]renderer.RowRange = undefined;
        const ranges: []const renderer.RowRange = if (fresh)
            &[_]renderer.RowRange{.{ .first = 0, .last = scene.height }}
        else
            renderer.changedRows(s.prev.?, img.*, &ranges_buf);
        if (ranges.len == 0) return;
        const dc = w32.GetDC(s.hwnd) orelse return;
        defer _ = w32.ReleaseDC(s.hwnd, dc);
        const stride: usize = @as(usize, scene.width) * 4;
        for (ranges) |r| {
            // `last` is the row after the range (ztk#2599).
            const rows = r.last - r.first;
            const src = img.pixels[r.first * stride ..][0 .. rows * stride];
            const dst = s.rows[0..src.len];
            // SetDIBitsToDevice reads BGRA.
            var i: usize = 0;
            while (i < src.len) : (i += 4) {
                dst[i] = src[i + 2];
                dst[i + 1] = src[i + 1];
                dst[i + 2] = src[i];
                dst[i + 3] = src[i + 3];
            }
            const info: w32.BITMAPINFOHEADER = .{ .biWidth = @intCast(scene.width), .biHeight = -@as(i32, @intCast(rows)) };
            _ = w32.SetDIBitsToDevice(dc, 0, @intCast(r.first), scene.width, rows, 0, 0, 0, rows, dst.ptr, &info, 0);
        }
    }
};
