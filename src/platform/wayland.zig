//! The Wayland backend. It connects to the compositor of WAYLAND_DISPLAY
//! with its own client of the wire protocol (`wl/wire.zig`), so it links
//! no library and runs in a static program. It makes one xdg toplevel and
//! turns the events of the compositor into `Event` values. The pointer,
//! the keyboard (with the key map of the compositor, read by `wl/xkb.zig`),
//! the close request, the fractional scale, the focus, the clipboard, and
//! the text of an input method all become events. The color scheme and
//! the accent color come from the Settings portal on the session bus, and
//! a `SettingChanged` signal of them gives an `appearance` event. The
//! font keys of GNOME in the portal give the font render settings
//! (`fontRender`, ztk#2170); a window gets gray glyphs with no subpixels.
//!
//! The main window renders with Vulkan when the compositor lists
//! XBGR8888 in `zwp_linux_dmabuf_v1` (the events of version 3, or the
//! default feedback of version 4, `wl/dmabuf.zig`) and the device can make
//! one of its modifiers: linear, or another one through
//! VK_EXT_image_drm_format_modifier. The device is the one of the DRM node
//! of the feedback. The modifiers other than linear come first, in the
//! order of the compositor, and linear is the last choice. Before the first
//! frame the compositor imports a small image with the `create` request of
//! `zwp_linux_buffer_params_v1`: its `failed` event moves to the next
//! modifier, and after the last one to the CPU renderer (ztk#2289). The
//! Vulkan renderer draws into a ring of 3 exported images with the
//! modifier that the compositor accepted, and each one is a `wl_buffer`
//! from `create_immed`. A draw waits
//! for the queue, so the buffer is complete at the commit. A scene with the
//! hash of the last scene commits no buffer. Without the GPU path, or after
//! a failed Vulkan draw, the CPU renderer draws into a `wl_shm` buffer, and
//! stderr gets the cause once (`ztk: the CPU renderer: ...`). The CPU path
//! keeps the last frame and draws again only the bounds of the quads that
//! changed (`drawCpu`), and a draw with no change commits no buffer. Each
//! buffer has the scene size in device pixels, and the scale goes to the
//! compositor through `wp_viewporter`
//! (fractional scale) or `wl_surface.set_buffer_scale`. Key repeat runs inside the backend: `wait` and
//! `poll` use the time of the next repeat.
//!
//! A screen reader reads the accessible nodes of the core through the
//! AT-SPI bridge of `atspi.zig`, which starts when `org.a11y.Status` of
//! the session bus asks for accessibility, and reads its bus in the same
//! poll as the socket.
//!
//! The pointer has its own event queue and an input thread that reads
//! it, so the pointer positions reach the render thread while the UI
//! thread is busy (a drag that the render thread moves). The input
//! thread puts the pointer events in the same list as the other events,
//! under a lock. Each thread that reads the socket wakes the other one
//! through a pipe, because the events that one thread reads can belong to
//! the queue of the other.
//!
//! The first window is the main window. Each later window that is not a
//! popup is another `xdg_toplevel` (`Pop` with `top`), which the CPU
//! renderer draws as it draws a popup, at the scale of the main window.
//! The keys go to the toplevel of the last `wl_keyboard.enter`.
//!
//! A window with `WindowOptions.popup` is an `xdg_popup` (`Pop`). An
//! `xdg_positioner` places the box of the popup: the window geometry of
//! the popup leaves out the margin of the shadow. The compositor flips
//! and slides the box, and the configure of the popup gives its place in
//! the window geometry of the parent, which the backend turns into
//! `Window.pos`. A popup with a grab uses the serial of the last press.
//! The pointer events go to the window of the surface under the pointer.
//! A finger on a touch screen (`wl_touch`) gives a `touch` event in the
//! window of the surface where it went down, and the core makes the
//! pointer events of the first finger. The events of a `wl_touch.frame`
//! go to the core as one set. A `cancel` ends each finger.
//! The keys stay on the main window, and the core gives them to the
//! posted menu. The surface of a popup has premultiplied alpha
//! (ARGB8888) and its own copy of the atlas.
//!
//! Each toplevel asks for server-side decorations with
//! `zxdg_decoration_manager_v1`. With no manager (GNOME, weston), or when
//! the compositor answers `client_side`, `decorations` tells the core to
//! draw the title bar (`titlebar.zig`), and `windowAction` sends its
//! move, resize, maximize, minimize, and window menu requests
//! (`wl/decor.zig`). The window geometry is then the whole surface.
//!
//! The requests and events come from the protocol XML files: wayland.xml,
//! xdg-shell, xdg-decoration, viewporter, fractional-scale, cursor-shape,
//! text-input-unstable-v3, and linux-dmabuf-v1 (docs/references/wayland.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const linux = std.os.linux;
const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const plat = @import("platform.zig");
const wire = @import("wl/wire.zig");
const dbus = @import("dbus.zig");
const portal = @import("portal.zig");
const shortcuts_mod = @import("shortcuts.zig");
const sni = @import("sni.zig");
const launcher = @import("launcher.zig");
const atspi = @import("atspi.zig");
const xkb = @import("wl/xkb.zig");
const decor = @import("wl/decor.zig");
const dmabuf_mod = @import("wl/dmabuf.zig");
const host = @import("../sys/host.zig");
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
const renderer = @import("../render/renderer.zig");
const scene_mod = @import("../scene.zig");
const Scene = scene_mod.Scene;
const Quad = scene_mod.Quad;
const vk_on = @import("build_options").vulkan;
const vulkan = if (vk_on) @import("../render/vulkan.zig") else @import("../render/vulkan_off.zig");

/// The interface numbers of the objects, for the dispatch of their events.
const I = struct {
    const registry: u16 = 1;
    const sync_cb: u16 = 2;
    const compositor: u16 = 3;
    const shm: u16 = 4;
    const shm_pool: u16 = 5;
    const buffer: u16 = 6;
    const surface: u16 = 7;
    const seat: u16 = 8;
    const pointer: u16 = 9;
    const keyboard: u16 = 10;
    const wm_base: u16 = 11;
    const positioner: u16 = 12;
    const xdg_surface: u16 = 13;
    const toplevel: u16 = 14;
    const popup: u16 = 15;
    const viewporter: u16 = 16;
    const viewport: u16 = 17;
    const frac_mgr: u16 = 18;
    const frac: u16 = 19;
    const deco_mgr: u16 = 20;
    const deco: u16 = 21;
    const cursor_mgr: u16 = 22;
    const cursor_dev: u16 = 23;
    const frame_cb: u16 = 24;
    const data_mgr: u16 = 25;
    const data_device: u16 = 26;
    const data_offer: u16 = 27;
    const data_source: u16 = 28;
    const ti_mgr: u16 = 29;
    const text_input: u16 = 30;
    const dmabuf: u16 = 31;
    const dmabuf_params: u16 = 32;
    const icon_mgr: u16 = 33;
    const icon: u16 = 34;
    const subtop: u16 = 35;
    const dmabuf_fb: u16 = 36;
    const touch: u16 = 37;
    const output: u16 = 38;
    const gestures: u16 = 39;
    const pinch: u16 = 40;
};

const shm_argb8888: u32 = 0;
const shm_xrgb8888: u32 = 1;
const shm_xbgr8888: u32 = 0x34324258;

/// The MIME types of UTF-8 text on the clipboard, best first.
const text_types = [_][]const u8{ "text/plain;charset=utf-8", "UTF8_STRING", "text/plain", "STRING", "TEXT" };

/// A buffer of the GPU path: an exported Vulkan image and its `wl_buffer`.
const GpuBuf = if (vk_on) struct {
    target: *vulkan.Target,
    buffer: u32,
    width: u32,
    height: u32,
    busy: bool = false,
} else void;

const Buf = struct {
    buffer: u32 = 0,
    data: []align(4096) u8 = &.{},
    width: u32 = 0,
    height: u32 = 0,
    busy: bool = false,
    owner: *Wayland,
    /// The CPU frame (`cpuframe.Back.seq`) that the buffer has, or 0 for none.
    seq: u64 = 0,
};

/// The most outputs that the backend keeps.
const max_outputs = 8;

/// One `wl_output`: its current mode in device pixels, its transform,
/// and its integer scale.
const Output = struct {
    id: u32 = 0,
    mode: geom.Size = .{ .w = 0, .h = 0 },
    transform: i32 = 0,
    scale: i32 = 1,

    /// The size of the output in logical pixels: the mode turned by the
    /// transform, at the scale of the window in 120ths, or else at the
    /// scale of the output.
    pub fn logical(o: Output, scale120: u32) ?geom.Size {
        if (o.mode.w <= 0 or o.mode.h <= 0) return null;
        // The transforms 1, 3, 5, and 7 turn the output by 90 or 270 degrees.
        const turned = @mod(o.transform, 2) == 1;
        const w: i64 = if (turned) o.mode.h else o.mode.w;
        const h: i64 = if (turned) o.mode.w else o.mode.h;
        const s: i64 = if (scale120 > 0) scale120 else @as(i64, @max(o.scale, 1)) * 120;
        return .{ .w = @intCast(@max(1, @divTrunc(w * 120 + @divTrunc(s, 2), s))), .h = @intCast(@max(1, @divTrunc(h * 120 + @divTrunc(s, 2), s))) };
    }
};

/// One popup surface, or one toplevel other than the main window. A
/// toplevel (`top`) has an `xdg_toplevel` in `popup`, no margin, and its
/// own decoration object and pointer shape.
/// A finger of `wl_touch`: its id, the window of its surface, and its last place.
const Finger = struct { id: ?i32 = null, win: ?*Window = null, x: f32 = 0, y: f32 = 0 };
const max_fingers = 10;

const Pop = struct {
    owner: *Wayland,
    win: *Window,
    surface: u32,
    xdg_surface: u32,
    popup: u32,
    top: bool = false,
    csd: Csd = .{},
    cursor: plat.Cursor = .default,
    viewport: u32 = 0,
    /// The margin of the surface around the window geometry, and the margin of the parent.
    margin: geom.Insets,
    parent_margin: geom.Insets,
    /// The popup that this one opened from. A popup of a toplevel has none.
    parent: ?*Pop = null,
    /// True with the grab of the seat. The popup of a popup may ask for a
    /// grab only when its parent has it.
    grabbed: bool = false,
    configured: bool = false,
    frame_cb: u32 = 0,
    bufs: [3]?*Buf = .{ null, null, null },
    atlas: Atlas,
    /// The title of a toplevel, for the screen readers.
    title: atspi.Title = .{},
};

/// An offer of data from another client: its MIME type of text, if any.
const Offer = struct { id: u32, text_type: ?usize = null, uris: bool = false };

pub const Options = struct {
    /// XDG_RUNTIME_DIR and WAYLAND_DISPLAY.
    runtime_dir: ?[]const u8 = null,
    display: ?[]const u8 = null,
    /// ZTK_NO_INPUT_THREAD=1: the pointer stays on the queue of the UI thread.
    no_input_thread: bool = false,
    /// ZTK_WAYLAND_DEBUG=1: each event goes to stderr as its interface number, object, and opcode.
    debug: bool = false,
    /// ZTK_RENDERER: cpu, vulkan, or auto.
    renderer: Renderer = .auto,
    /// DBUS_SESSION_BUS_ADDRESS, for the portals. Null: `unix:path=` the
    /// file `bus` in the runtime folder.
    bus_address: ?[]const u8 = null,
    /// The app id of the toplevel. A compositor finds the `.desktop` file
    /// of this name. A bundled app has the name of its program file.
    app_id: []const u8 = "ztk",
    /// ZTK_ACCESSIBILITY=1: the AT-SPI bridge starts with no request of
    /// a screen reader.
    accessibility: bool = false,
    /// ZTK_WAYLAND_CSD=1: the core draws the title bar also on a
    /// compositor with server-side decorations.
    client_decorations: bool = false,
};

/// The decorations of one toplevel: the decoration object (0: the core
/// draws the title bar), the mode of its last configure, the states of
/// the last configure of the toplevel, and the size of the last
/// `xdg_surface.set_window_geometry`.
const Csd = struct {
    deco: u32 = 0,
    mode: u32 = 0,
    states: plat.Decorations = .{},
    geom_set: geom.Size = .{},
    /// The actions of `wm_capabilities`; all of them until the event comes.
    caps: plat.WmCaps = .{},
    /// The largest size of `configure_bounds`, or 0 for no bound.
    bounds: geom.Size = .{},
    /// True after the first buffer of the mapped toplevel. The render
    /// thread sets it.
    shown: bool = false,

    /// The compositor does not show the toplevel. A toplevel with no
    /// buffer yet still draws its first frame, which maps it.
    fn suspended(c: *const Csd) bool {
        return c.states.suspended and @atomicLoad(bool, &c.shown, .acquire);
    }

    fn client(c: *const Csd) bool {
        return c.deco == 0 or c.mode == decor.mode_client;
    }
};

/// The renderer of the main window. `auto` uses Vulkan when the device and
/// the compositor share dma-bufs, and else the CPU renderer. `vulkan` makes
/// `init` fail without the GPU path.
pub const Renderer = enum { auto, cpu, vulkan };

/// The time limit for the read of the data of a drop.
const drop_total_us: i64 = 10_000_000;

pub const Wayland = struct {
    gpa: std.mem.Allocator,
    conn: *wire.Conn,
    opts: Options,
    registry: u32 = 0,
    compositor: u32 = 0,
    compositor_version: u32 = 0,
    wm_base: u32 = 0,
    seat: u32 = 0,
    shm: u32 = 0,
    viewporter: u32 = 0,
    fractional_mgr: u32 = 0,
    decoration_mgr: u32 = 0,
    cursor_mgr: u32 = 0,
    data_mgr: u32 = 0,
    ti_mgr: u32 = 0,
    dmabuf: u32 = 0,
    /// The global of `xdg-toplevel-icon-v1`, or 0 when the compositor has none.
    icon_mgr: u32 = 0,
    /// The icon of the toplevel and its buffers, which live until the next icon.
    icon: u32 = 0,
    icon_bufs: std.ArrayListUnmanaged(*Buf) = .empty,
    /// The default feedback of `zwp_linux_dmabuf_v1` version 4, or 0.
    dmabuf_fb: u32 = 0,
    /// The formats and modifiers that the compositor lists.
    dmabuf_formats: dmabuf_mod.Formats,
    /// The modifiers of XBGR8888 that both the compositor and the device accept.
    gpu_mods: [16]u64 = undefined,
    gpu_mod_count: usize = 0,
    /// The answer to the `create` of the import probe (`probeImport`).
    probe: enum { idle, pending, created, failed } = .idle,
    /// The `wl_buffer` of the event `created` of the probe.
    probe_buffer: u32 = 0,
    /// The GPU path of the main window, with a ring of 3 buffers.
    gpu: if (vk_on) ?*vulkan.Vulkan else void = if (vk_on) null else {},
    gbufs: [3]?*GpuBuf = .{ null, null, null },
    /// A hash of the last scene that the GPU path drew, to skip a frame with no change.
    scene_hash: u64 = 0,
    /// The session bus, for the portals: opened at the first dialog.
    bus: ?*dbus.Conn = null,
    bus_failed: bool = false,
    /// The setting for less motion of the portal, read once, and then
    /// from its `SettingChanged` signals.
    less_motion: ?bool = null,
    motion_read: bool = false,
    /// The one limit of time of the startup reads of settings (ztk#68).
    startup: dbus.Budget = .{},
    /// True after a startup read: each new shared bus adds the match of
    /// `SettingChanged`.
    settings_watch: bool = false,
    /// The dark scheme and the accent color of the portal, read once, and
    /// then from its `SettingChanged` signals. Null: the portal has none.
    look: ?portal.Look = null,
    look_read: bool = false,
    /// The title bar settings of the portal.
    tb_prefs: plat.TitlebarPrefs = .{},
    /// The state of `ztk::taskbar`, and a request for attention that
    /// waits for the focus of the window.
    taskbar: plat.Taskbar = .{},
    urgent: bool = false,
    /// The AT-SPI bridge for screen readers, while one asks for it, and
    /// the hook of the core that gives the nodes.
    a11y: ?*atspi.Bridge = null,
    access_hook: ?plat.AccessTree = null,
    a11y_watch: bool = false,
    /// The title of the main window, for the screen readers.
    title: atspi.Title = .{},
    /// True while a surface of the app has the keyboard.
    has_keyboard: bool = false,
    /// The tray icons (StatusNotifierItem), after the first `trayCreate`.
    tray: ?sni.Tray = null,
    /// The global shortcuts of the portal, after the first `hotkeyAdd`.
    shortcuts: ?shortcuts_mod.Shortcuts = null,
    /// True while a portal call waits on the bus: the poll leaves the bus alone.
    bus_wait: bool = false,
    /// The state of `wm attributes` that the backend sent.
    win_state: plat.WindowState = .{},
    /// The states of the last configure of the toplevel: maximized and
    /// full screen, which the user can also change in the compositor.
    maximized: bool = false,
    fullscreen_now: bool = false,
    /// The size of the window before it was maximized or full screen.
    normal_size: geom.Size = .{},
    /// The decorations of the main window.
    csd: Csd = .{},
    /// A configure of the toplevel changed the size: the next configure
    /// of the xdg surface gives a frame.
    size_changed: bool = false,
    /// A configure that changed the size waits for its ack until a frame
    /// of that size commits (`commit`): the ack and the buffer go in one
    /// commit, so the compositor shows no old frame at the new size. 0 for none.
    ack_serial: u32 = 0,
    ack_size: geom.Size = .{},
    /// The commits since the configure of `ack_serial` with a frame of another size.
    ack_misses: u8 = 0,
    /// The logical size of the frame that draws now (`Frame.logical_w`).
    draw_size: geom.Size = .{},
    /// The version of `wl_data_device_manager`.
    data_version: u32 = 0,
    /// The kinds of drops that the main window accepts, and the drag of
    /// another app over it: its offer, the MIME type, and the data of the
    /// last drop, which lives until the next poll.
    drop_types: plat.DropTypes = .{},
    drag_offer: u32 = 0,
    drag_mime: ?[]const u8 = null,
    /// The serial of the enter, the types of the offer, the types of the
    /// drop target under the pointer, the last point, and whether the core
    /// has an `enter` with no `leave`.
    drag_serial: u32 = 0,
    drag_uris: bool = false,
    drag_text: ?usize = null,
    drag_want: plat.DropTypes = .{},
    drag_at: [2]f32 = .{ 0, 0 },
    drag_inside: bool = false,
    drop_test: ?plat.DropTest = null,
    drop_data: []u8 = &.{},
    drop_prev: []u8 = &.{},
    /// A drag out of a window (`ztk::dnd drag`): its data source, the
    /// data as a `text/uri-list` and as text, and the answer of the target.
    out_source: u32 = 0,
    out_uris: []u8 = &.{},
    out_text: []const u8 = "",
    out_action: u32 = 0,
    out_done: bool = false,
    pointer: u32 = 0,
    keyboard: u32 = 0,
    touch: u32 = 0,
    /// `zwp_pointer_gestures_v1` and the pinch of the pointer, with the
    /// scale of the last update of the pinch.
    gestures: u32 = 0,
    pinch: u32 = 0,
    pinch_scale: f32 = 1,
    /// The fingers on the touch screen, from `down` to `up` or `cancel`,
    /// under `lock`, because a popup that closes clears its window.
    fingers: [max_fingers]Finger = @splat(.{}),
    /// The events of the fingers since the last `wl_touch.frame`, under
    /// `lock`. The frame moves them to `events` as one set, so the core
    /// sees each finger of a frame at its new place.
    touch_frame: std.ArrayListUnmanaged(Event) = .empty,
    /// The finger that went down on an empty screen: the core makes it the
    /// pointer, so its place also goes to the render thread.
    lead: ?i32 = null,
    cursor_device: u32 = 0,
    data_device: u32 = 0,
    text_input: u32 = 0,
    surface: u32 = 0,
    xdg_surface: u32 = 0,
    toplevel: u32 = 0,
    viewport: u32 = 0,
    fractional: u32 = 0,
    window: ?*Window = null,
    configured: bool = false,
    frame_cb: u32 = 0,
    /// The callback of the last `wl_display.sync`, and true after its `done`.
    sync_cb: u32 = 0,
    sync_done: bool = false,
    scale120: u32 = 120,
    int_scale: u32 = 1,
    /// True after the compositor told the scale of the main surface:
    /// `wp_fractional_scale_v1.preferred_scale` or
    /// `wl_surface.preferred_buffer_scale`.
    scale_told: bool = false,
    /// The outputs of the compositor (`wl_output`), and the last output
    /// that the main surface entered, or 0. `winfo screenwidth` gives
    /// the size of that output (ztk#1482).
    outputs: [max_outputs]Output = @splat(.{}),
    output_count: usize = 0,
    cur_output: u32 = 0,
    events: std.ArrayListUnmanaged(Event) = .empty,
    bufs: [2]?*Buf = .{ null, null },
    /// The back image of the CPU path, its damage, and its frame count.
    back: cpuframe.Back = .{},
    /// The compositor lists XBGR8888 in wl_shm.
    shm_xbgr: bool = false,
    px: f32 = 0,
    /// The source of the axis events of the current frame (wl_pointer 5).
    axis_source: u32 = 0,
    py: f32 = 0,
    buttons: u8 = 0,
    mods: Mods = .{},
    keymap: ?xkb.Keymap = null,
    mod_mask: u32 = 0,
    group: u32 = 0,
    repeat_rate: i32 = 25,
    repeat_delay: i32 = 600,
    repeat_key: ?u32 = null,
    repeat_at_us: i64 = 0,
    last_serial: u32 = 0,
    /// The clipboard got its text before the first input event, so with
    /// no serial: the first focus sends it again.
    selection_waits: bool = false,
    pointer_serial: u32 = 0,
    /// The shape of the pointer over the main window.
    cursor: plat.Cursor = .default,
    /// The popup surfaces, under `lock`, because the input thread reads them.
    pops: std.ArrayListUnmanaged(*Pop) = .empty,
    /// The window of the surface under the pointer, under `lock`.
    ptr_win: ?*Window = null,
    /// The toplevel window with the keyboard focus. Null: the main window.
    key_win: ?*Window = null,
    /// The serial of the last press of a key or a button, for the grab of a popup.
    press_serial: u32 = 0,
    /// The image that `draw` last made, for the tests.
    last_image: ?Image = null,
    frames_committed: u32 = 0,
    /// The atlas page that the draw reads. Patches fill it.
    atlas: Atlas,
    /// The lock of `events`, `mods`, and `buttons`, which the input thread also uses.
    lock: SpinLock = .{},
    input_thread: ?std.Thread = null,
    input_quit: std.atomic.Value(bool) = .init(false),
    /// Pipes that wake the UI thread and the input thread: read end, write end.
    wake_ui: [2]i32 = .{ -1, -1 },
    wake_input: [2]i32 = .{ -1, -1 },
    /// The offers of the data device, and the offer of the selection.
    offers: std.ArrayListUnmanaged(Offer) = .empty,
    selection: ?Offer = null,
    /// The source of our selection and its text, while it is the selection.
    source: u32 = 0,
    source_text: []u8 = &.{},
    /// The text of an input method, waiting for `done`, and the copies for the events.
    ime_preedit: std.ArrayListUnmanaged(u8) = .empty,
    ime_caret: u32 = 0,
    ime_commit: std.ArrayListUnmanaged(u8) = .empty,
    ime_has_preedit: bool = false,
    ime_has_commit: bool = false,
    /// The text around the insert cursor, as the last `textContext` gave
    /// it: `ime_ctx` is before ++ after, and the cursor is at byte
    /// `ime_ctx_at`. A `delete_surrounding_text` counts bytes, and the
    /// core counts characters, so the backend converts with this copy.
    ime_ctx: std.ArrayListUnmanaged(u8) = .empty,
    ime_ctx_at: usize = 0,
    /// The bytes of a `delete_surrounding_text`, run at the next `done`.
    ime_del_before: u32 = 0,
    ime_del_after: u32 = 0,
    ime_out: [2]std.ArrayListUnmanaged(u8) = .{ .empty, .empty },

    pub fn init(gpa: std.mem.Allocator, opts: Options) !*Wayland {
        const conn = wire.Conn.connect(gpa, opts.runtime_dir, opts.display) catch return error.NoWaylandDisplay;
        const w = try make(gpa, conn, opts);
        errdefer w.deinit();
        w.registry = try w.new(I.registry, .main, 0);
        try w.conn.send(1, 1, .{w.registry});
        try w.roundtrip();
        if (w.compositor == 0 or w.wm_base == 0 or w.shm == 0) return error.MissingGlobals;
        try w.roundtrip();
        try w.startGpu();
        return w;
    }

    /// The backend on an open connection, with the pipe that wakes the UI
    /// thread. The pipe does not wait for a pointer: `vWake` of another
    /// thread needs it on a machine with a touch screen alone too.
    fn make(gpa: std.mem.Allocator, conn: *wire.Conn, opts: Options) !*Wayland {
        const w = gpa.create(Wayland) catch |e| {
            conn.deinit();
            return e;
        };
        w.* = .{ .gpa = gpa, .conn = conn, .opts = opts, .atlas = Atlas.init(gpa), .dmabuf_formats = .init(gpa) };
        w.wake_ui = makePipe();
        return w;
    }

    pub fn deinit(w: *Wayland) void {
        if (w.input_thread) |t| {
            w.input_quit.store(true, .release);
            wakeFd(w.wake_input[1]);
            t.join();
            w.input_thread = null;
        }
        for ([_]i32{ w.wake_ui[0], w.wake_ui[1], w.wake_input[0], w.wake_input[1] }) |fd| if (fd >= 0) {
            _ = linux.close(fd);
        };
        for (w.bufs) |b| if (b) |buf| freeBuf(w, buf);
        w.dropIcon();
        w.icon_bufs.deinit(w.gpa);
        if (w.a11y) |b| b.deinit();
        w.a11y = null;
        if (vk_on) if (w.gpu) |v| {
            for (w.gbufs) |b| if (b) |gb| w.freeGpuBuf(v, gb);
            v.deinit();
        };
        if (w.dmabuf_fb != 0) w.destroy(w.dmabuf_fb, 0);
        if (w.dmabuf != 0) w.destroy(w.dmabuf, 0);
        w.dmabuf_formats.deinit();
        if (w.tray) |*t| t.deinit();
        if (w.shortcuts) |*s| s.deinit();
        if (w.bus) |b| b.deinit();
        w.atlas.deinit();
        w.back.deinit(w.gpa);
        if (w.last_image) |p| w.gpa.free(p.pixels);
        if (w.keymap) |*k| k.deinit();
        if (w.text_input != 0) w.destroy(w.text_input, 0);
        if (w.data_device != 0) w.destroy(w.data_device, 2);
        if (w.source != 0) w.destroy(w.source, 1);
        for (w.offers.items) |o| w.destroyOffer(o.id);
        if (w.selection) |o| w.destroyOffer(o.id);
        if (w.cursor_device != 0) w.destroy(w.cursor_device, 0);
        if (w.keyboard != 0) w.destroy(w.keyboard, 0);
        if (w.pinch != 0) w.destroy(w.pinch, 0);
        if (w.pointer != 0) w.destroy(w.pointer, 1);
        if (w.touch != 0) w.destroy(w.touch, 0);
        if (w.fractional != 0) w.destroy(w.fractional, 0);
        if (w.viewport != 0) w.destroy(w.viewport, 0);
        if (w.toplevel != 0) w.destroy(w.toplevel, 0);
        if (w.xdg_surface != 0) w.destroy(w.xdg_surface, 0);
        if (w.surface != 0) w.destroy(w.surface, 0);
        w.conn.deinit();
        w.gpa.free(w.source_text);
        w.gpa.free(w.drop_data);
        w.gpa.free(w.drop_prev);
        w.offers.deinit(w.gpa);
        w.ime_preedit.deinit(w.gpa);
        w.ime_ctx.deinit(w.gpa);
        w.ime_commit.deinit(w.gpa);
        for (&w.ime_out) |*o| o.deinit(w.gpa);
        w.events.deinit(w.gpa);
        w.touch_frame.deinit(w.gpa);
        w.pops.deinit(w.gpa);
        w.gpa.destroy(w);
    }

    pub fn platform(w: *Wayland) Platform {
        return .{ .ptr = w, .vtable = if (w.portalFiles()) &vtable_portal else &vtable, .live = true, .popups = true, .tray_menus = true };
    }

    const vtable: Platform.VTable = .{
        .name = "wayland",
        .deinit = vDeinit,
        .screenSize = vScreenSize,
        .createWindow = vCreateWindow,
        .destroyWindow = vDestroyWindow,
        .setTitle = vSetTitle,
        .setVisible = vSetVisible,
        .setIcon = vSetIcon,
        .requestSize = vRequestSize,
        .setMinSize = vSetMinSize,
        .setMaxSize = vSetMaxSize,
        .requestFrame = vRequestFrame,
        .wait = vWait,
        .wake = vWake,
        .poll = vPoll,
        .nowUs = vNowUs,
        .target = vTarget,
        .external_images = true,
        .setCursor = vSetCursor,
        .clipboardSet = vClipboardSet,
        .clipboardGet = vClipboardGet,
        .textInput = vTextInput,
        .textContext = vTextContext,
        .setWindowState = vSetWindowState,
        .windowZoomed = vWindowZoomed,
        .decorations = vDecorations,
        .titlebarPrefs = vTitlebarPrefs,
        .windowAction = vWindowAction,
        .reducedMotion = vReducedMotion,
        .appearance = vAppearance,
        .fontRender = vFontRender,
        .dropTypes = vDropTypes,
        .setDropTest = vSetDropTest,
        .dragStart = vDragStart,
        .trayCreate = vTrayCreate,
        .traySet = vTraySet,
        .trayDrop = vTrayDrop,
        .menuSet = vMenuSet,
        .menuEntrySet = vMenuEntrySet,
        .menuDrop = vMenuDrop,
        .taskbarSet = vTaskbarSet,
        .attention = vAttention,
        .setAccessTree = vSetAccessTree,
        .accessFocus = vAccessFocus,
        .accessChanged = vAccessChanged,
        .announce = vAnnounce,
        .hotkeyAdd = vHotkeyAdd,
        .hotkeyRemove = vHotkeyRemove,
    };

    /// With a file chooser portal: `tk_getOpenFile` and the others use it.
    /// Without one, the core draws the file dialogs.
    const vtable_portal: Platform.VTable = blk: {
        var v = vtable;
        v.fileDialog = vFileDialog;
        break :blk v;
    };

    /// The integer scale of all the outputs, or null when they have none
    /// or more than one.
    fn commonScale(outs: []const Output) ?u32 {
        if (outs.len == 0) return null;
        const s = outs[0].scale;
        for (outs[1..]) |o| if (o.scale != s) return null;
        return @intCast(@max(s, 1));
    }

    fn outputById(w: *Wayland, id: u32) ?*Output {
        for (w.outputs[0..w.output_count]) |*o| if (o.id == id) return o;
        return null;
    }

    /// The size of the output of the main window, or of the first output
    /// with a mode, in logical pixels.
    fn vScreenSize(ptr: *anyopaque) ?geom.Size {
        const w = self(ptr);
        if (w.outputById(w.cur_output)) |o| if (o.logical(w.scale120)) |s| return s;
        for (w.outputs[0..w.output_count]) |o| if (o.logical(w.scale120)) |s| return s;
        return null;
    }

    fn self(ptr: *anyopaque) *Wayland {
        return @ptrCast(@alignCast(ptr));
    }

    fn push(w: *Wayland, e: Event) void {
        w.lock.lock();
        w.events.append(w.gpa, e) catch {};
        w.lock.unlock();
        if (on_input_thread) wakeFd(w.wake_ui[1]);
    }

    // ---- Requests ----

    fn new(w: *Wayland, iface: u16, queue: wire.Queue, fd_events: u32) !u32 {
        return w.conn.newObject(iface, queue, fd_events);
    }

    /// Sends a request. A failed send marks the connection as lost, and the next read reports it.
    fn req(w: *Wayland, id: u32, op: u16, args: anytype) void {
        if (id == 0) return;
        w.conn.send(id, op, args) catch {};
    }

    /// Sends the destructor request of an object and forgets its id.
    fn destroy(w: *Wayland, id: u32, op: u16) void {
        if (id == 0) return;
        w.req(id, op, .{});
        w.conn.destroyed(id);
    }

    fn flush(w: *Wayland) void {
        w.conn.flush() catch {};
    }

    /// Sends `wl_display.sync` and reads events until its callback is done.
    /// It has no time limit, as in libwayland: a compositor that starts
    /// can be busy for many seconds, and its window must come then
    /// (ztk#2511). A lost connection ends the wait with an error.
    fn roundtrip(w: *Wayland) !void {
        const cb = try w.new(I.sync_cb, .main, 0);
        w.sync_cb = cb;
        w.sync_done = false;
        try w.conn.send(1, 0, .{cb});
        try w.conn.flush();
        const start = nowUs();
        var told = false;
        while (true) {
            w.dispatchMain();
            if (w.sync_done) return;
            _ = try w.readWait(100);
            if (!told and nowUs() - start >= 5_000_000) {
                told = true;
                // The test of this waits 5.5 s on purpose, and a test writes nothing.
                if (!@import("builtin").is_test) std.debug.print("ztk: waits for the Wayland compositor, which does not answer\n", .{});
            }
        }
    }

    /// Waits up to `ms` (-1: no limit) for the socket or the wake pipe, and
    /// reads the socket. It returns true when the socket was readable.
    fn readWait(w: *Wayland, ms: i32) !bool {
        var pfd = [_]linux.pollfd{
            .{ .fd = w.conn.fd, .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = w.wake_ui[0], .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = -1, .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = if (w.a11y) |b| b.pollFd() else -1, .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = -1, .events = linux.POLL.IN, .revents = 0 },
        };
        // The session bus, when the backend reads its SettingChanged signals.
        if ((w.motion_read or w.look_read or w.a11y_watch or w.tray != null) and !w.bus_wait) if (w.bus) |b| {
            pfd[2].fd = b.fd;
        };
        // The connection of the global shortcuts. A call of the shortcuts
        // can leave signals in its pending list.
        if (w.shortcuts) |*s| {
            pfd[4].fd = s.bus.fd;
            if (s.bus.pending.items.len > 0) w.onShortcuts(false);
        }
        const r = linux.poll(&pfd, 5, ms);
        if (@as(isize, @bitCast(r)) <= 0) return false;
        drainFd(w.wake_ui[0]);
        if (pfd[2].fd >= 0 and pfd[2].revents != 0) w.onBus();
        if (pfd[3].fd >= 0 and pfd[3].revents != 0) if (w.a11y) |b| {
            // The press of a screen reader has no serial of an input. A menu
            // that it posts asks for no grab: with the serial of an old key,
            // the compositor closes the menu at once. So a click into another
            // program does not close the menu, and that is on purpose.
            const serial = @atomicRmw(u32, &w.press_serial, .Xchg, 0, .acq_rel);
            defer _ = @cmpxchgStrong(u32, &w.press_serial, 0, serial, .acq_rel, .acquire);
            b.onReadable();
        };
        if (pfd[4].fd >= 0 and pfd[4].revents != 0) w.onShortcuts(true);
        if (pfd[0].revents & (linux.POLL.IN | linux.POLL.HUP | linux.POLL.ERR) == 0) return false;
        const got = try w.conn.read();
        if (got & 2 != 0) w.wakeInput();
        return true;
    }

    fn dispatchMain(w: *Wayland) void {
        while (w.conn.next(.main)) |e| {
            w.handle(e);
            w.conn.release(e);
        }
    }

    // ---- The input thread ----

    threadlocal var on_input_thread: bool = false;

    const SpinLock = struct {
        held: std.atomic.Value(bool) = .init(false),
        fn lock(l: *SpinLock) void {
            while (l.held.swap(true, .acquire)) std.atomic.spinLoopHint();
        }
        fn unlock(l: *SpinLock) void {
            l.held.store(false, .release);
        }
    };

    /// The wake of another thread (#827): the pipe of the UI thread,
    /// which `readWait` polls.
    fn vWake(ptr: *anyopaque) void {
        wakeFd(self(ptr).wake_ui[1]);
    }

    fn wakeFd(fd: i32) void {
        if (fd < 0) return;
        const one = [1]u8{1};
        _ = linux.write(fd, &one, 1);
    }

    fn drainFd(fd: i32) void {
        if (fd < 0) return;
        var buf: [64]u8 = undefined;
        while (true) {
            const rc = linux.read(fd, &buf, buf.len);
            if (@as(isize, @bitCast(rc)) <= 0) return;
        }
    }

    fn makePipe() [2]i32 {
        var fds: [2]i32 = .{ -1, -1 };
        const rc = linux.pipe2(&fds, .{ .NONBLOCK = true, .CLOEXEC = true });
        if (@as(isize, @bitCast(rc)) < 0) return .{ -1, -1 };
        return fds;
    }

    /// Moves the pointer and the touch screen to their own queue and starts
    /// the input thread. With no pipe, no thread, or `no_input_thread`, they
    /// stay on the queue of the UI thread.
    fn startInput(w: *Wayland) void {
        if (w.opts.no_input_thread) return;
        if (w.wake_input[0] < 0) w.wake_input = makePipe();
        if (w.wake_ui[0] < 0 or w.wake_input[0] < 0) return;
        w.conn.setQueue(w.pointer, .input);
        if (w.pinch != 0) w.conn.setQueue(w.pinch, .input);
        if (w.touch != 0) w.conn.setQueue(w.touch, .input);
        w.input_thread = std.Thread.spawn(.{}, inputLoop, .{w}) catch blk: {
            w.conn.setQueue(w.pointer, .main);
            if (w.pinch != 0) w.conn.setQueue(w.pinch, .main);
            if (w.touch != 0) w.conn.setQueue(w.touch, .main);
            break :blk null;
        };
    }

    fn inputLoop(w: *Wayland) void {
        on_input_thread = true;
        while (!w.input_quit.load(.acquire)) {
            w.dispatchInput();
            w.flush();
            var pfd = [_]linux.pollfd{
                .{ .fd = w.conn.fd, .events = linux.POLL.IN, .revents = 0 },
                .{ .fd = w.wake_input[0], .events = linux.POLL.IN, .revents = 0 },
            };
            const r = linux.poll(&pfd, 2, -1);
            if (@as(isize, @bitCast(r)) > 0 and pfd[0].revents & (linux.POLL.HUP | linux.POLL.ERR) != 0) return;
            if (@as(isize, @bitCast(r)) > 0 and pfd[0].revents & linux.POLL.IN != 0) {
                const got = w.conn.read() catch return;
                // The events of the UI queue that this thread read.
                if (got & 1 != 0) wakeFd(w.wake_ui[1]);
            }
            drainFd(w.wake_input[0]);
        }
    }

    fn dispatchInput(w: *Wayland) void {
        while (w.conn.next(.input)) |e| {
            w.handle(e);
            w.conn.release(e);
        }
    }

    /// After a read by the UI thread: the pointer events that it read wait in the queue of the input thread.
    fn wakeInput(w: *Wayland) void {
        if (w.input_thread != null) wakeFd(w.wake_input[1]);
    }

    // ---- The dispatch of events ----

    fn handle(w: *Wayland, e: wire.Event) void {
        if (w.opts.debug) std.debug.print("wayland: event iface {d} object {d} op {d} ({d} bytes, {d} fds)\n", .{ e.iface, e.id, e.op, e.data.len, e.nfds });
        var a = e.args();
        switch (e.iface) {
            I.registry => if (e.op == 0) {
                const name = a.uint();
                const iface = a.string() orelse return;
                const version = a.uint();
                w.onGlobal(name, iface, version) catch {};
            },
            I.sync_cb => if (e.id == w.sync_cb) {
                w.sync_done = true;
                w.conn.destroyed(e.id);
            },
            I.wm_base => if (e.op == 0) {
                w.req(w.wm_base, 3, .{a.uint()});
                w.flush();
            },
            I.xdg_surface => {
                const serial = a.uint();
                // A new size of the toplevel, or a configure after one
                // that waits: the ack goes with the frame of the size.
                const wait = e.id == w.xdg_surface and w.configured and (w.size_changed or w.ack_serial != 0);
                if (wait) {
                    w.ack_serial = serial;
                    w.ack_size = if (w.window) |win| win.size else .{};
                    w.ack_misses = 0;
                } else w.req(e.id, 4, .{serial});
                if (w.popById(e.id, .xdg_surface)) |p| {
                    if (p.configured) return;
                    p.configured = true;
                    w.push(.{ .frame = .{ .window = p.win, .time_us = nowUs() } });
                } else if (!w.configured) {
                    w.configured = true;
                    // The first frame needs no callback.
                    if (w.window) |win| w.push(.{ .frame = .{ .window = win, .time_us = nowUs() } });
                } else if (w.size_changed) {
                    // A new size draws at once: a compositor applies a
                    // state such as maximized at the commit of the new
                    // size, and it can hold the frame callback until then.
                    w.size_changed = false;
                    if (w.window) |win| w.push(.{ .frame = .{ .window = win, .time_us = nowUs() } });
                }
            },
            I.toplevel => switch (e.op) {
                0 => {
                    const width = a.int();
                    const height = a.int();
                    // The states: an array of u32, 1 maximized, 2 fullscreen.
                    const states = a.array();
                    const st = toplevelStates(states);
                    const win = w.window orelse return;
                    const was_csd = w.csd.states;
                    w.csd.states = decor.states(states);
                    const was_big = w.maximized or w.fullscreen_now;
                    const big = st.maximized or st.fullscreen;
                    // The size before a maximize or a full screen comes back
                    // when the compositor leaves the size to the client.
                    if (big and !was_big) w.normal_size = win.size;
                    w.maximized = st.maximized;
                    w.fullscreen_now = st.fullscreen;
                    var size: geom.Size = .{ .w = width, .h = height };
                    if ((width <= 0 or height <= 0) and was_big and !big and w.normal_size.w > 0) size = w.normal_size;
                    // The first size stays inside the bounds of the compositor.
                    if (!w.configured and (width <= 0 or height <= 0)) size = clampBounds(win.size, w.csd.bounds);
                    // A window that comes back from suspended paints again.
                    w.resumed(win, was_csd, w.csd.states);
                    if (size.w > 0 and size.h > 0 and (win.size.w != size.w or win.size.h != size.h)) {
                        win.size = size;
                        w.push(.{ .resize = .{ .window = win, .size = win.size } });
                        w.size_changed = true;
                    } else if (!std.meta.eql(was_csd, w.csd.states)) {
                        // The drawn title bar shows the new state.
                        w.push(.{ .resize = .{ .window = win, .size = win.size } });
                    }
                },
                1 => if (w.window) |win| w.push(.{ .close = .{ .window = win } }),
                2 => w.csd.bounds = .{ .w = a.int(), .h = a.int() },
                3 => w.onCaps(&w.csd, a.array(), w.window),
                else => {},
            },
            I.subtop => if (w.popById(e.id, .popup)) |p| switch (e.op) {
                0 => {
                    const width = a.int();
                    const height = a.int();
                    const was = p.csd.states;
                    p.csd.states = decor.states(a.array());
                    w.resumed(p.win, was, p.csd.states);
                    if (width > 0 and height > 0 and (p.win.size.w != width or p.win.size.h != height)) {
                        p.win.size = .{ .w = width, .h = height };
                        w.push(.{ .resize = .{ .window = p.win, .size = p.win.size } });
                    } else if (!std.meta.eql(was, p.csd.states)) {
                        w.push(.{ .resize = .{ .window = p.win, .size = p.win.size } });
                    }
                },
                1 => w.push(.{ .close = .{ .window = p.win } }),
                2 => p.csd.bounds = .{ .w = a.int(), .h = a.int() },
                3 => w.onCaps(&p.csd, a.array(), p.win),
                else => {},
            },
            I.popup => if (w.popById(e.id, .popup)) |p| switch (e.op) {
                0 => {
                    const x = a.int();
                    const y = a.int();
                    // The place of the window geometry in the window geometry of the parent.
                    const pos: geom.Point = .{ .x = x - p.margin.left + p.parent_margin.left, .y = y - p.margin.top + p.parent_margin.top };
                    if (pos.x == p.win.pos.x and pos.y == p.win.pos.y) return;
                    p.win.pos = pos;
                    if (p.configured) w.push(.{ .resize = .{ .window = p.win, .size = p.win.size } });
                },
                1 => w.push(.{ .close = .{ .window = p.win } }),
                else => {},
            },
            I.deco => if (e.op == 0) w.onDecoMode(e.id, a.uint()),
            I.frac => if (e.op == 0) {
                w.scale_told = true;
                w.setScale(a.uint());
            },
            I.output => {
                const o = w.outputById(e.id) orelse return;
                switch (e.op) {
                    // geometry: x, y, the size in mm, the subpixel order,
                    // the make, the model, and the transform.
                    0 => {
                        for (0..5) |_| _ = a.int();
                        _ = a.string();
                        _ = a.string();
                        o.transform = a.int();
                    },
                    // mode: the flags (1 current), the width, and the height.
                    1 => if (a.uint() & 1 != 0) {
                        const mw = a.int();
                        const mh = a.int();
                        o.mode = .{ .w = mw, .h = mh };
                    },
                    3 => o.scale = std.math.clamp(a.int(), 1, 16),
                    else => {},
                }
            },
            I.surface => if (e.op == 0 and e.id == w.surface) {
                // enter: the main surface is on this output. A compositor
                // that tells no scale of the surface (wl_compositor before
                // version 6, no fractional scale) gets the integer scale of
                // the output, as weston 9 needs (ztk#2303).
                w.cur_output = a.uint();
                if (!w.scale_told and w.fractional == 0 and w.compositor_version >= 3) if (w.outputById(w.cur_output)) |o| {
                    w.int_scale = @intCast(o.scale);
                    w.setScale(w.int_scale * 120);
                };
            } else if (e.op == 2 and e.id == w.surface) {
                // The integer scale counts only without the fractional scale.
                if (w.fractional != 0) return;
                w.scale_told = true;
                w.int_scale = @intCast(std.math.clamp(a.int(), 1, 16));
                w.setScale(w.int_scale * 120);
            },
            I.frame_cb => {
                const time_ms = a.uint();
                w.conn.destroyed(e.id);
                if (e.id == w.frame_cb) {
                    w.frame_cb = 0;
                    if (w.window) |win| w.push(.{ .frame = .{ .window = win, .time_us = @as(i64, time_ms) * 1000 } });
                } else if (w.popById(e.id, .frame_cb)) |p| {
                    p.frame_cb = 0;
                    w.push(.{ .frame = .{ .window = p.win, .time_us = @as(i64, time_ms) * 1000 } });
                }
            },
            I.buffer => if (e.op == 0) w.onRelease(e.id),
            I.shm => if (e.op == 0 and a.uint() == shm_xbgr8888) {
                w.shm_xbgr = true;
            },
            I.seat => if (e.op == 0) w.onCapabilities(a.uint()),
            I.pointer => w.onPointer(e.op, &a),
            I.keyboard => w.onKeyboard(e.op, &a),
            I.touch => w.onTouch(e.op, &a),
            I.pinch => w.onPinch(e.op, &a),
            I.data_device => w.onDataDevice(e.op, &a),
            I.data_offer => if (e.op == 0) w.onOfferType(e.id, a.string() orelse return),
            I.data_source => w.onSource(e.id, e.op, &a),
            I.text_input => w.onTextInput(e.op, &a),
            I.dmabuf => if (e.op == 1) {
                const format = a.uint();
                const hi = a.uint();
                const lo = a.uint();
                w.dmabuf_formats.addV3(format, hi, lo) catch {};
            },
            I.dmabuf_fb => w.onFeedback(e.op, &a),
            I.dmabuf_params => if (w.probe == .pending) {
                if (e.op == 0) {
                    w.probe_buffer = a.uint();
                    w.probe = .created;
                } else if (e.op == 1) w.probe = .failed;
            },
            else => {},
        }
    }

    /// An event of the default dma-buf feedback (version 4).
    fn onFeedback(w: *Wayland, op: u16, a: *wire.Args) void {
        const f = &w.dmabuf_formats;
        switch (op) {
            0 => f.feedbackDone(),
            1 => {
                const fd = a.fd();
                const size = a.uint();
                defer _ = linux.close(fd);
                if (size == 0) return;
                const map = linux.mmap(null, size, .{ .READ = true }, .{ .TYPE = .PRIVATE }, fd, 0);
                if (@as(isize, @bitCast(map)) < 0) return;
                defer _ = linux.munmap(@ptrFromInt(map), size);
                f.setTable(@as([*]const u8, @ptrFromInt(map))[0..size]) catch {};
            },
            2 => f.setMainDevice(a.array()),
            3 => f.trancheDone() catch {},
            4 => f.trancheDevice(a.array()),
            5 => f.trancheFormats(a.array()) catch {},
            6 => f.trancheFlags(a.uint()),
            else => {},
        }
    }

    // ---- The registry ----

    fn bind(w: *Wayland, name: u32, iface_name: []const u8, iface: u16, version: u32, fd_events: u32) !u32 {
        const id = try w.new(iface, .main, fd_events);
        try w.conn.send(w.registry, 0, .{ name, wire.Str{ .s = iface_name }, version, id });
        return id;
    }

    fn onGlobal(w: *Wayland, name: u32, i: []const u8, version: u32) !void {
        if (std.mem.eql(u8, i, "wl_compositor")) {
            w.compositor_version = @min(version, 6);
            w.compositor = try w.bind(name, i, I.compositor, w.compositor_version, 0);
        } else if (std.mem.eql(u8, i, "xdg_wm_base")) {
            w.wm_base = try w.bind(name, i, I.wm_base, @min(version, 6), 0);
        } else if (std.mem.eql(u8, i, "wl_seat") and w.seat == 0) {
            w.seat = try w.bind(name, i, I.seat, @min(version, 5), 0);
            w.makeDevices();
        } else if (std.mem.eql(u8, i, "wl_shm")) {
            w.shm = try w.bind(name, i, I.shm, 1, 0);
        } else if (std.mem.eql(u8, i, "wp_viewporter")) {
            w.viewporter = try w.bind(name, i, I.viewporter, 1, 0);
        } else if (std.mem.eql(u8, i, "wp_fractional_scale_manager_v1")) {
            w.fractional_mgr = try w.bind(name, i, I.frac_mgr, 1, 0);
        } else if (std.mem.eql(u8, i, "zxdg_decoration_manager_v1")) {
            w.decoration_mgr = try w.bind(name, i, I.deco_mgr, 1, 0);
        } else if (std.mem.eql(u8, i, "wp_cursor_shape_manager_v1")) {
            w.cursor_mgr = try w.bind(name, i, I.cursor_mgr, 1, 0);
        } else if (std.mem.eql(u8, i, "wl_data_device_manager")) {
            w.data_version = @min(version, 3);
            w.data_mgr = try w.bind(name, i, I.data_mgr, w.data_version, 0);
            w.makeDevices();
        } else if (std.mem.eql(u8, i, "zwp_linux_dmabuf_v1") and version >= 3) {
            // Version 3 sends the modifiers as events. Version 4 moves them
            // to a feedback with a table, the main device, and tranches.
            const v = @min(version, 4);
            w.dmabuf = try w.bind(name, i, I.dmabuf, v, 0);
            w.dmabuf_formats.version = v;
            if (v >= 4) {
                // Event 1 (format_table) has a descriptor.
                w.dmabuf_fb = try w.new(I.dmabuf_fb, .main, 1 << 1);
                w.req(w.dmabuf, 2, .{w.dmabuf_fb});
            }
        } else if (std.mem.eql(u8, i, "xdg_toplevel_icon_manager_v1")) {
            w.icon_mgr = try w.bind(name, i, I.icon_mgr, 1, 0);
        } else if (std.mem.eql(u8, i, "wl_output") and w.output_count < max_outputs) {
            const id = try w.bind(name, i, I.output, @min(version, 2), 0);
            w.outputs[w.output_count] = .{ .id = id };
            w.output_count += 1;
        } else if (std.mem.eql(u8, i, "zwp_pointer_gestures_v1")) {
            w.gestures = try w.bind(name, i, I.gestures, 1, 0);
            w.makePinch();
        } else if (std.mem.eql(u8, i, "zwp_text_input_manager_v3")) {
            w.ti_mgr = try w.bind(name, i, I.ti_mgr, 1, 0);
            w.makeDevices();
        }
    }

    /// The pinch of the pointer, from `get_pinch_gesture` (request 1), on
    /// the queue of the pointer.
    fn makePinch(w: *Wayland) void {
        if (w.gestures == 0 or w.pointer == 0 or w.pinch != 0) return;
        w.pinch = w.new(I.pinch, .main, 0) catch return;
        w.req(w.gestures, 1, .{ w.pinch, w.pointer });
        if (w.input_thread != null) w.conn.setQueue(w.pinch, .input);
    }

    /// The objects of the seat that need a second global: the data device and the text input.
    fn makeDevices(w: *Wayland) void {
        if (w.seat == 0) return;
        if (w.data_mgr != 0 and w.data_device == 0) {
            w.data_device = w.new(I.data_device, .main, 0) catch 0;
            // Event 0 (data_offer) makes a wl_data_offer.
            w.conn.setCreates(w.data_device, 0, I.data_offer);
            w.req(w.data_mgr, 1, .{ w.data_device, w.seat });
        }
        if (w.ti_mgr != 0 and w.text_input == 0) {
            w.text_input = w.new(I.text_input, .main, 0) catch 0;
            w.req(w.ti_mgr, 1, .{ w.text_input, w.seat });
        }
    }

    // ---- The window ----

    fn setScale(w: *Wayland, s120: u32) void {
        if (w.scale120 == s120 or s120 == 0) return;
        w.scale120 = s120;
        if (w.window) |win| {
            win.scale = @as(f32, @floatFromInt(s120)) / 120.0;
            w.push(.{ .scale = .{ .window = win, .scale = win.scale } });
        }
        // The other toplevels draw at the scale of the main window.
        for (w.pops.items) |p| if (p.top) {
            p.win.scale = @as(f32, @floatFromInt(s120)) / 120.0;
            w.push(.{ .scale = .{ .window = p.win, .scale = p.win.scale } });
        };
    }

    fn vCreateWindow(ptr: *anyopaque, opts: plat.WindowOptions) anyerror!*Window {
        const w = self(ptr);
        if (opts.popup) |p| return w.createPopup(opts.size, p);
        if (w.window != null) return w.createTop(opts);
        const win = try w.gpa.create(Window);
        win.* = .{ .size = opts.size };
        w.window = win;
        w.surface = try w.new(I.surface, .main, 0);
        w.req(w.compositor, 0, .{w.surface});
        w.xdg_surface = try w.new(I.xdg_surface, .main, 0);
        w.req(w.wm_base, 2, .{ w.xdg_surface, w.surface });
        w.toplevel = try w.new(I.toplevel, .main, 0);
        w.req(w.xdg_surface, 1, .{w.toplevel});
        w.req(w.toplevel, 3, .{wire.Str{ .s = w.opts.app_id }});
        if (opts.title.len > 0) vSetTitle(ptr, win, opts.title) else w.req(w.toplevel, 2, .{wire.Str{ .s = "ztk" }});
        w.csd.deco = try w.askDecorations(w.toplevel);
        if (w.fractional_mgr != 0 and w.viewporter != 0) {
            w.fractional = try w.new(I.frac, .main, 0);
            w.req(w.fractional_mgr, 1, .{ w.fractional, w.surface });
            w.viewport = try w.new(I.viewport, .main, 0);
            w.req(w.viewporter, 1, .{ w.viewport, w.surface });
        }
        w.req(w.surface, 6, .{});
        // Wait for the first configure.
        try w.roundtrip();
        var spins: u32 = 0;
        while (!w.configured and spins < 50) : (spins += 1) try w.roundtrip();
        // The compositor tells the scale of the surface only after its
        // first frame: until then the window has the scale of the
        // outputs, when they all have the same one, so the first frame
        // is not drawn at scale 1 on a screen at scale 2 (ztk#2303).
        if (!w.scale_told and (w.fractional != 0 or w.compositor_version >= 3)) if (commonScale(w.outputs[0..w.output_count])) |s| {
            w.int_scale = s;
            w.setScale(s * 120);
        };
        win.scale = @as(f32, @floatFromInt(w.scale120)) / 120.0;
        return win;
    }

    fn vDestroyWindow(ptr: *anyopaque, win: *Window) void {
        const w = self(ptr);
        if (popOf(win)) |p| return w.destroyPopup(p);
        if (w.a11y) |b| b.closed(win);
        w.lock.lock();
        if (w.window == win) w.window = null;
        w.lock.unlock();
        w.gpa.destroy(win);
    }

    fn vDeinit(ptr: *anyopaque) void {
        self(ptr).deinit();
    }

    /// `wm withdraw` hides the window: a null buffer unmaps the surface
    /// (xdg-shell). `wm deiconify` maps it again as xdg-shell asks: a
    /// commit with no buffer, then the first frame at the next configure.
    /// The renderer draws nothing while `configured` is false.
    fn vSetVisible(ptr: *anyopaque, win: *Window, on: bool) void {
        const w = self(ptr);
        var surface: u32 = 0;
        if (popOf(win)) |p| {
            if (p.configured == on) return;
            p.configured = false;
            p.frame_cb = 0;
            @atomicStore(bool, &p.csd.shown, false, .release);
            surface = p.surface;
        } else if (w.window == win) {
            if (w.configured == on) return;
            w.configured = false;
            w.frame_cb = 0;
            @atomicStore(bool, &w.csd.shown, false, .release);
            surface = w.surface;
        }
        if (surface == 0) return;
        if (!on) w.req(surface, 1, .{ @as(u32, 0), @as(i32, 0), @as(i32, 0) });
        w.req(surface, 6, .{});
        w.flush();
    }

    fn vSetTitle(ptr: *anyopaque, win: *Window, title: []const u8) void {
        const w = self(ptr);
        // A string of the protocol has no zero byte, and the title has a limit of 255 bytes.
        var end: usize = @min(title.len, 255);
        if (std.mem.indexOfScalar(u8, title[0..end], 0)) |z| end = z;
        while (end > 0 and end < title.len and title[end] & 0xc0 == 0x80) end -= 1;
        const top = if (popOf(win)) |p| (if (p.top) p.popup else return) else w.toplevel;
        w.req(top, 2, .{wire.Str{ .s = title[0..end] }});
        (if (popOf(win)) |p| &p.title else &w.title).set(title[0..end]);
        if (w.a11y) |b| b.changed(win);
        w.flush();
    }

    /// The icon of the toplevel with `xdg-toplevel-icon-v1`: one `wl_shm`
    /// buffer of ARGB8888 for each photo. The protocol needs a square
    /// buffer, so a photo that is not square goes in the middle of a clear
    /// square. The icon applies at the next commit of the surface. A
    /// compositor without the protocol shows the icon of the `.desktop`
    /// file of the app id.
    fn vSetIcon(ptr: *anyopaque, win: *Window, icons: []const plat.TrayIcon, _: bool) void {
        const w = self(ptr);
        if (w.icon_mgr == 0 or w.toplevel == 0 or popOf(win) != null) return;
        w.dropIcon();
        w.icon = w.new(I.icon, .main, 0) catch return;
        w.req(w.icon_mgr, 1, .{w.icon});
        for (icons) |ic| {
            const side = @max(ic.width, ic.height);
            if (side == 0) continue;
            const b = w.makeBuf(side, side, shm_argb8888) catch continue;
            w.icon_bufs.append(w.gpa, b) catch {
                w.freeBuf(b);
                continue;
            };
            fillIcon(b.data, side, ic);
            w.req(w.icon, 2, .{ b.buffer, @as(i32, 1) });
        }
        w.req(w.icon_mgr, 2, .{ w.toplevel, w.icon });
        vRequestFrame(ptr, win);
        w.flush();
    }

    /// Copies a photo into a square buffer of `side` pixels: premultiplied
    /// alpha in the byte order B, G, R, A of ARGB8888, with the photo in
    /// the middle.
    fn fillIcon(data: []u8, side: u32, ic: plat.TrayIcon) void {
        @memset(data, 0);
        const ox = (side - ic.width) / 2;
        const oy = (side - ic.height) / 2;
        for (0..ic.height) |y| for (0..ic.width) |x| {
            const s = ic.pixels[(y * ic.width + x) * 4 ..][0..4];
            const d = data[((y + oy) * side + x + ox) * 4 ..][0..4];
            const a: u32 = s[3];
            d[0] = @intCast((@as(u32, s[2]) * a + 127) / 255);
            d[1] = @intCast((@as(u32, s[1]) * a + 127) / 255);
            d[2] = @intCast((@as(u32, s[0]) * a + 127) / 255);
            d[3] = s[3];
        };
    }

    /// Destroys the icon object and then its buffers, as the protocol
    /// needs the buffers while the icon exists.
    fn dropIcon(w: *Wayland) void {
        w.destroy(w.icon, 0);
        w.icon = 0;
        for (w.icon_bufs.items) |b| w.freeBuf(b);
        w.icon_bufs.clearRetainingCapacity();
    }

    fn vRequestSize(ptr: *anyopaque, win: *Window, size: geom.Size) void {
        const w = self(ptr);
        if (win.size.w == size.w and win.size.h == size.h) return;
        // The compositor sets the size of a maximized or full screen window,
        // and Weston ends a client that commits another one. The size is for
        // the window after that state.
        if (popOf(win) == null and (w.maximized or w.fullscreen_now)) {
            w.normal_size = size;
            return;
        }
        win.size = size;
        if (popOf(win)) |p| {
            const m = p.margin;
            w.req(p.xdg_surface, 3, .{ m.left, m.top, @max(size.w - m.left - m.right, 1), @max(size.h - m.top - m.bottom, 1) });
        }
        w.push(.{ .resize = .{ .window = win, .size = size } });
    }

    /// Asks for server-side decorations of a toplevel. Gives the decoration
    /// object, or 0 with no manager or with ZTK_WAYLAND_CSD=1.
    fn askDecorations(w: *Wayland, toplevel: u32) !u32 {
        if (w.decoration_mgr == 0 or w.opts.client_decorations) return 0;
        const dec = try w.new(I.deco, .main, 0);
        w.req(w.decoration_mgr, 1, .{ dec, toplevel });
        w.req(dec, 1, .{decor.mode_server});
        return dec;
    }

    /// The mode of a `zxdg_toplevel_decoration_v1.configure`. A change
    /// sends a resize, so the core adds or removes the drawn title bar.
    fn onDecoMode(w: *Wayland, id: u32, mode: u32) void {
        var c: *Csd = &w.csd;
        var win: ?*Window = null;
        if (id == w.csd.deco) {
            win = w.window;
        } else {
            w.lock.lock();
            for (w.pops.items) |p| if (p.top and p.csd.deco == id) {
                c = &p.csd;
                win = p.win;
            };
            w.lock.unlock();
        }
        const x = win orelse return;
        if (c.mode == mode) return;
        c.mode = mode;
        w.push(.{ .resize = .{ .window = x, .size = x.size } });
    }

    const CsdOf = struct { c: *Csd, toplevel: u32 };

    /// The decorations and the `xdg_toplevel` of a window: the main window or another toplevel.
    fn csdOf(w: *Wayland, win: *Window) ?CsdOf {
        if (win == w.window) return if (w.toplevel != 0) .{ .c = &w.csd, .toplevel = w.toplevel } else null;
        const p = popOf(win) orelse return null;
        return if (p.top) .{ .c = &p.csd, .toplevel = p.popup } else null;
    }

    /// The core draws the title bar of a toplevel with no decoration object
    /// (no manager, or ZTK_WAYLAND_CSD=1), or when the compositor answers
    /// `client_side`.
    fn vDecorations(ptr: *anyopaque, win: *Window) plat.Decorations {
        const x = self(ptr).csdOf(win) orelse return .{};
        var d = x.c.states;
        d.client = x.c.client();
        d.suspended = x.c.suspended();
        d.caps = x.c.caps;
        return d;
    }

    /// A request of the drawn title bar. A move, a resize, and the window
    /// menu use the serial of the last press.
    fn vWindowAction(ptr: *anyopaque, win: *Window, act: plat.WindowAction) void {
        const w = self(ptr);
        const x = w.csdOf(win) orelse return;
        const r = decor.requestOf(act);
        const serial = @atomicLoad(u32, &w.press_serial, .acquire);
        if (r.args != .none and (w.seat == 0 or serial == 0)) return;
        switch (r.args) {
            .none => w.req(x.toplevel, r.op, .{}),
            .seat_serial => w.req(x.toplevel, r.op, .{ w.seat, serial }),
            .seat_serial_edges => w.req(x.toplevel, r.op, .{ w.seat, serial, r.edges }),
            .seat_serial_point => w.req(x.toplevel, r.op, .{ w.seat, serial, r.x, r.y }),
        }
        w.flush();
    }

    /// A window with a drawn title bar has no shadow, so its window
    /// geometry is the whole surface. The request applies at the next commit.
    fn setGeometry(w: *Wayland, c: *Csd, xdg_surface: u32, size: geom.Size) void {
        if (!c.client() or (c.geom_set.w == size.w and c.geom_set.h == size.h)) return;
        w.req(xdg_surface, 3, .{ @as(i32, 0), @as(i32, 0), size.w, size.h });
        c.geom_set = size;
    }

    fn vSetMinSize(ptr: *anyopaque, win: *Window, size: geom.Size) void {
        const w = self(ptr);
        const top = if (popOf(win)) |p| (if (p.top) p.popup else return) else w.toplevel;
        w.req(top, 8, .{ size.w, size.h });
    }

    /// `xdg_toplevel.set_max_size`: the size of the window geometry, 0 for no limit.
    /// It applies at the next commit.
    fn vSetMaxSize(ptr: *anyopaque, win: *Window, size: geom.Size) void {
        const w = self(ptr);
        const top = if (popOf(win)) |p| (if (p.top) p.popup else return) else w.toplevel;
        w.req(top, 7, .{ size.w, size.h });
    }

    fn vNowUs(_: *anyopaque) i64 {
        return nowUs();
    }

    fn nowUs() i64 {
        var ts: linux.timespec = undefined;
        _ = linux.clock_gettime(.MONOTONIC, &ts);
        return @as(i64, ts.sec) * 1_000_000 + @divFloor(@as(i64, ts.nsec), 1000);
    }

    // ---- Frames ----

    /// Gives a frame to a window that the compositor shows again: its
    /// requests of the time before had no frame callback.
    fn resumed(w: *Wayland, win: *Window, was: plat.Decorations, now: plat.Decorations) void {
        if (was.suspended and !now.suspended) w.push(.{ .frame = .{ .window = win, .time_us = nowUs() } });
    }

    /// Reads `wm_capabilities`. A change paints the bar again.
    fn onCaps(w: *Wayland, c: *Csd, array: []const u8, win: ?*Window) void {
        const was = c.caps;
        c.caps = decor.caps(array);
        if (win) |x| if (was != c.caps) w.push(.{ .resize = .{ .window = x, .size = x.size } });
    }

    /// A size clamped to the bounds of `configure_bounds`; a bound of 0 is none.
    fn clampBounds(size: geom.Size, b: geom.Size) geom.Size {
        var s = size;
        if (b.w > 0 and s.w > b.w) s.w = b.w;
        if (b.h > 0 and s.h > b.h) s.h = b.h;
        return s;
    }

    fn vRequestFrame(ptr: *anyopaque, win: *Window) void {
        const w = self(ptr);
        if (popOf(win)) |p| {
            // A suspended window gets no frame callback, so it does not paint.
            if (p.frame_cb != 0 or !p.configured or p.csd.suspended()) return;
            p.frame_cb = w.new(I.frame_cb, .main, 0) catch return;
            w.req(p.surface, 3, .{p.frame_cb});
            w.req(p.surface, 6, .{});
            w.flush();
            return;
        }
        if (w.frame_cb != 0 or !w.configured or w.surface == 0 or w.csd.suspended()) return;
        w.frame_cb = w.new(I.frame_cb, .main, 0) catch return;
        w.req(w.surface, 3, .{w.frame_cb});
        w.req(w.surface, 6, .{});
        w.flush();
    }

    // ---- The wait and the poll ----

    fn vWait(ptr: *anyopaque, timeout_us: ?i64) void {
        const w = self(ptr);
        w.dispatchMain();
        w.lock.lock();
        const pending = w.events.items.len > 0;
        w.lock.unlock();
        if (pending) return;
        var limit = timeout_us;
        if (w.repeat_key != null) {
            const left = @max(w.repeat_at_us - nowUs(), 0);
            limit = if (limit) |l| @min(l, left) else left;
        }
        if (w.a11y) |b| if (b.leftUs()) |left| {
            limit = if (limit) |l| @min(l, left) else left;
        };
        w.flush();
        const ms: i32 = if (limit) |l| @intCast(@min(@divFloor(l +| 999, 1000), std.math.maxInt(i32))) else -1;
        _ = w.readWait(ms) catch w.lost();
        w.dispatchMain();
    }

    /// The connection is gone: the window gets a close event, once.
    fn lost(w: *Wayland) void {
        if (w.window) |win| w.push(.{ .close = .{ .window = win } });
        w.lock.lock();
        w.window = null;
        w.lock.unlock();
    }

    fn vPoll(ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void {
        const w = self(ptr);
        w.flush();
        // A read that does not block gets events that wait on the socket.
        _ = w.readWait(0) catch w.lost();
        w.dispatchMain();
        if (w.a11y) |b| b.update();
        w.runRepeat();
        w.lock.lock();
        defer w.lock.unlock();
        if (w.a11y) |b| b.sawEvents(w.events.items);
        try out.appendSlice(gpa, w.events.items);
        w.events.clearRetainingCapacity();
    }

    fn runRepeat(w: *Wayland) void {
        const key = w.repeat_key orelse return;
        const now = nowUs();
        if (now < w.repeat_at_us or w.repeat_rate <= 0) return;
        w.pushKey(key, true, true);
        w.repeat_at_us += @divFloor(1_000_000, @as(i64, w.repeat_rate));
        if (w.repeat_at_us < now) w.repeat_at_us = now;
    }

    // ---- The seat ----

    fn onCapabilities(w: *Wayland, caps: u32) void {
        // A seat that loses its pointer or its keyboard makes the object
        // inert. Release it, so that a new device gets a new object.
        if (caps & 1 == 0 and w.pointer != 0) {
            if (w.cursor_device != 0) w.destroy(w.cursor_device, 0);
            w.cursor_device = 0;
            // Request 0 of the pinch is destroy.
            w.destroy(w.pinch, 0);
            w.pinch = 0;
            // Request 1 of wl_pointer (version 3) is release.
            w.destroy(w.pointer, 1);
            w.pointer = 0;
            w.lock.lock();
            w.buttons = 0;
            w.lock.unlock();
        }
        if (caps & 2 == 0 and w.keyboard != 0) {
            w.destroy(w.keyboard, 0);
            w.keyboard = 0;
            w.repeat_key = null;
        }
        if (caps & 4 == 0 and w.touch != 0) {
            w.lock.lock();
            w.endFingers(timeMs());
            w.lock.unlock();
            // Request 0 of wl_touch (version 3) is release.
            w.destroy(w.touch, 0);
            w.touch = 0;
        }
        if (caps & 1 != 0 and w.pointer == 0) {
            w.pointer = w.new(I.pointer, .main, 0) catch return;
            w.req(w.seat, 0, .{w.pointer});
            if (w.cursor_mgr != 0) {
                w.cursor_device = w.new(I.cursor_dev, .main, 0) catch 0;
                w.req(w.cursor_mgr, 1, .{ w.cursor_device, w.pointer });
            }
            w.makePinch();
            if (w.input_thread != null) w.conn.setQueue(w.pointer, .input) else w.startInput();
        }
        if (caps & 2 != 0 and w.keyboard == 0) {
            // Event 0 (keymap) has a file descriptor.
            w.keyboard = w.new(I.keyboard, .main, 1) catch return;
            w.req(w.seat, 1, .{w.keyboard});
        }
        if (caps & 4 != 0 and w.touch == 0) {
            w.touch = w.new(I.touch, .main, 0) catch return;
            w.req(w.seat, 2, .{w.touch});
            if (w.input_thread != null) w.conn.setQueue(w.touch, .input);
        }
    }

    /// The events of `wl_touch`: down 0, up 1, motion 2, frame 3, cancel 4.
    /// The places are in surface pixels, as those of the pointer.
    fn onTouch(w: *Wayland, op: u16, a: *wire.Args) void {
        w.lock.lock();
        const n = w.events.items.len;
        defer {
            const added = w.events.items.len > n;
            w.lock.unlock();
            if (added and on_input_thread) wakeFd(w.wake_ui[1]);
        }
        switch (op) {
            0 => {
                const serial = a.uint();
                const time = a.uint();
                const surf = a.uint();
                const id = a.int();
                // A move of the window or the grab of a popup can use the serial of a finger.
                @atomicStore(u32, &w.press_serial, serial, .release);
                var win = w.window;
                for (w.pops.items) |p| if (p.surface == surf) {
                    win = p.win;
                };
                if (w.fingerOf(id) orelse w.fingerOf(null)) |f| {
                    if (w.lead == null) w.lead = id;
                    f.* = .{ .id = id, .win = win, .x = a.fixed(), .y = a.fixed() };
                    w.feedLead(f);
                    w.queueFinger(f, .began, time);
                }
            },
            1 => {
                _ = a.uint();
                const time = a.uint();
                if (w.fingerOf(a.int())) |f| {
                    w.queueFinger(f, .ended, time);
                    if (w.lead == f.id) w.lead = null;
                    f.* = .{};
                }
            },
            2 => {
                const time = a.uint();
                if (w.fingerOf(a.int())) |f| {
                    f.x = a.fixed();
                    f.y = a.fixed();
                    w.feedLead(f);
                    w.queueFinger(f, .moved, time);
                }
            },
            3 => w.flushFrame(),
            4 => w.endFingers(timeMs()),
            else => {},
        }
    }

    /// Gives the place of the lead finger to the render thread, as `motion`
    /// does for the pointer. The caller has `lock`.
    fn feedLead(w: *Wayland, f: *const Finger) void {
        if (f.id != w.lead) return;
        if (f.win) |x| if (x == w.window) x.feedPointer(f.x, f.y);
    }

    /// Moves the events of the frame to `events`. The caller has `lock`.
    fn flushFrame(w: *Wayland) void {
        w.events.appendSlice(w.gpa, w.touch_frame.items) catch {};
        w.touch_frame.clearRetainingCapacity();
    }

    fn fingerOf(w: *Wayland, id: ?i32) ?*Finger {
        for (&w.fingers) |*f| if (f.id == id) return f;
        return null;
    }

    /// Adds the event of a finger to the list. The caller has `lock`.
    fn queueFinger(w: *Wayland, f: *const Finger, phase: event.TouchPhase, time: u32) void {
        const win = f.win orelse return;
        w.touch_frame.append(w.gpa, .{ .touch = .{ .window = win, .id = @bitCast(f.id.?), .phase = phase, .x = f.x, .y = f.y, .time_ms = time } }) catch {};
    }

    /// Cancels each finger on the screen: the compositor took the touch
    /// for a gesture of its own, or the seat lost the touch screen. A
    /// cancel comes with no frame, so the events of the open frame go out
    /// first, and the cancels after them. The caller has `lock`.
    fn endFingers(w: *Wayland, time: u32) void {
        for (&w.fingers) |*f| if (f.id != null) {
            w.queueFinger(f, .cancelled, time);
            f.* = .{};
        };
        w.lead = null;
        w.flushFrame();
    }

    fn timeMs() u32 {
        return @truncate(@as(u64, @intCast(@divFloor(nowUs(), 1000))));
    }

    fn currentMods(w: *Wayland) Mods {
        w.lock.lock();
        defer w.lock.unlock();
        var m = w.mods;
        m.button1 = w.buttons & 1 != 0;
        m.button2 = w.buttons & 2 != 0;
        m.button3 = w.buttons & 4 != 0;
        return m;
    }

    fn onPointer(w: *Wayland, op: u16, a: *wire.Args) void {
        switch (op) {
            0 => {
                const serial = a.uint();
                const surf = a.uint();
                w.lock.lock();
                w.ptr_win = w.window;
                for (w.pops.items) |p| if (p.surface == surf) {
                    w.ptr_win = p.win;
                };
                w.lock.unlock();
                w.px = a.fixed();
                w.py = a.fixed();
                w.pointer_serial = serial;
                var shape: plat.Cursor = if (surf == w.surface) w.cursor else .default;
                for (w.pops.items) |p| if (p.surface == surf and p.top) {
                    shape = p.cursor;
                };
                w.applyCursor(shape);
                w.motion();
            },
            1 => {
                w.lock.lock();
                const win = w.ptr_win orelse w.window;
                w.ptr_win = null;
                w.lock.unlock();
                if (win) |x| w.push(.{ .leave = .{ .window = x } });
            },
            2 => {
                _ = a.uint();
                w.px = a.fixed();
                w.py = a.fixed();
                w.motion();
            },
            3 => {
                const serial = a.uint();
                _ = a.uint();
                const code = a.uint();
                const state = a.uint();
                const button: u8 = switch (code) {
                    0x110 => 1,
                    0x112 => 2,
                    0x111 => 3,
                    else => return,
                };
                const pressed = state == 1;
                if (pressed) @atomicStore(u32, &w.press_serial, serial, .release);
                const before = w.currentMods();
                if (w.pointerWindow()) |win| w.push(.{ .button = .{ .window = win, .button = button, .pressed = pressed, .x = w.px, .y = w.py, .mods = before, .time_ms = timeMs() } });
                const bit: u8 = @as(u8, 1) << @intCast(button - 1);
                w.lock.lock();
                if (pressed) w.buttons |= bit else w.buttons &= ~bit;
                w.lock.unlock();
            },
            4 => {
                _ = a.uint();
                const axis = a.uint();
                // The value is in surface pixels. A finger on a touchpad or
                // a continuous source scrolls by those pixels (#830); a
                // wheel step is 10 pixels, and the event counts steps.
                const pixels = w.axis_source == 1 or w.axis_source == 2;
                const v = if (pixels) a.fixed() else a.fixed() / 10;
                if (w.pointerWindow()) |win| w.push(.{ .scroll = .{
                    .window = win,
                    .dx = if (axis == 1) v else 0,
                    .dy = if (axis == 0) v else 0,
                    .x = w.px,
                    .y = w.py,
                    .mods = w.currentMods(),
                    .time_ms = timeMs(),
                    .pixels = pixels,
                } });
            },
            // frame: the end of a group of events, so the next group
            // has its own source.
            5 => w.axis_source = 0,
            // axis_source of wl_seat 5: wheel 0, finger 1, continuous 2,
            // wheel tilt 3. It comes before the axis events of its frame.
            6 => w.axis_source = a.uint(),
            else => {},
        }
    }

    /// The events of `zwp_pointer_gesture_pinch_v1`: begin (0), update (1)
    /// with the scale since the begin, and end (2), at the point of the
    /// pointer.
    fn onPinch(w: *Wayland, op: u16, a: *wire.Args) void {
        const phase = pinchStep(op, a, &w.pinch_scale) orelse return;
        const win = w.pointerWindow() orelse return;
        w.push(.{ .pinch = .{ .window = win, .phase = phase, .scale = w.pinch_scale, .x = w.px, .y = w.py, .mods = w.currentMods(), .time_ms = timeMs() } });
    }

    /// The step of a pinch event, and its scale since the begin in
    /// `scale`. An end with `cancelled` is a cancel.
    fn pinchStep(op: u16, a: *wire.Args, scale: *f32) ?event.TouchPhase {
        switch (op) {
            0 => {
                scale.* = 1;
                return .began;
            },
            1 => {
                _ = a.uint();
                _ = a.fixed();
                _ = a.fixed();
                const v = a.fixed();
                if (v > 0) scale.* = v;
                return .moved;
            },
            2 => {
                _ = a.uint();
                _ = a.uint();
                return if (a.int() != 0) .cancelled else .ended;
            },
            else => return null,
        }
    }

    /// A motion event, and the position for the render thread. The lock keeps
    /// the window alive while the render thread gets the position.
    fn motion(w: *Wayland) void {
        const m = w.currentMods();
        w.lock.lock();
        const win = w.ptr_win orelse w.window;
        if (win) |x| if (x == w.window) x.feedPointer(w.px, w.py);
        w.lock.unlock();
        if (win) |x| w.push(.{ .motion = .{ .window = x, .x = w.px, .y = w.py, .mods = m, .time_ms = timeMs() } });
    }

    fn pointerWindow(w: *Wayland) ?*Window {
        w.lock.lock();
        defer w.lock.unlock();
        return w.ptr_win orelse w.window;
    }

    // ---- The pointer shape ----

    fn shapeNumber(c: plat.Cursor) u32 {
        return switch (c) {
            .default, .none => 1,
            .help => 3,
            .pointer => 4,
            .progress => 5,
            .wait => 6,
            .crosshair => 8,
            .text => 9,
            .move => 13,
            .not_allowed => 15,
            .grab => 16,
            .grabbing => 17,
            .ew_resize => 26,
            .ns_resize => 27,
            .nesw_resize => 28,
            .nwse_resize => 29,
        };
    }

    fn applyCursor(w: *Wayland, c: plat.Cursor) void {
        if (c == .none) {
            // wl_pointer.set_cursor with no surface hides the pointer.
            if (w.pointer == 0 or w.pointer_serial == 0) return;
            w.req(w.pointer, 0, .{ w.pointer_serial, @as(u32, 0), @as(i32, 0), @as(i32, 0) });
            w.flush();
            return;
        }
        if (w.cursor_device == 0 or w.pointer_serial == 0) return;
        w.req(w.cursor_device, 1, .{ w.pointer_serial, shapeNumber(c) });
        w.flush();
    }

    fn vSetCursor(ptr: *anyopaque, win: *Window, shape: plat.Cursor) void {
        const w = self(ptr);
        if (popOf(win)) |p| {
            if (!p.top or p.cursor == shape) return;
            p.cursor = shape;
        } else {
            if (win != w.window or w.cursor == shape) return;
            w.cursor = shape;
        }
        if (w.pointerWindow() == win) w.applyCursor(shape);
    }

    // ---- The keyboard ----

    fn onKeyboard(w: *Wayland, op: u16, a: *wire.Args) void {
        switch (op) {
            0 => {
                const format = a.uint();
                const fd = a.fd();
                const size = a.uint();
                defer if (fd >= 0) {
                    _ = linux.close(fd);
                };
                // Format 1 is xkb_v1.
                if (format != 1 or fd < 0 or size == 0) return;
                const rc = linux.mmap(null, size, .{ .READ = true }, .{ .TYPE = .PRIVATE }, fd, 0);
                if (@as(isize, @bitCast(rc)) < 0) return;
                const map: [*]const u8 = @ptrFromInt(rc);
                defer _ = linux.munmap(map, size);
                const src = std.mem.sliceTo(map[0..size], 0);
                const km = xkb.Keymap.parse(w.gpa, src) catch |err| {
                    if (w.opts.debug) std.debug.print("wayland: the key map: {s}\n", .{@errorName(err)});
                    return;
                };
                if (w.keymap) |*k| k.deinit();
                w.keymap = km;
            },
            1 => {
                // The focus ends a request for attention.
                w.has_keyboard = true;
                if (w.urgent) {
                    w.urgent = false;
                    w.sendLauncher();
                }
                // The compositor takes a selection only with the serial of
                // an input event, and this can be the first one (ztk#2511).
                w.last_serial = a.uint();
                if (w.selection_waits and w.source != 0) {
                    w.setSelection();
                    w.flush();
                }
                // The grab of a popup moves the keyboard to the popup, and
                // the keys stay on the toplevel that had them.
                const win = w.topOfSurface(a.uint()) orelse return;
                w.key_win = if (win == w.window) null else win;
                w.push(.{ .focus = .{ .window = win, .focused = true } });
                if (w.a11y) |b| b.activate(win, true);
            },
            2 => {
                w.repeat_key = null;
                w.has_keyboard = false;
                // The grab of a posted menu takes the keyboard: the
                // toplevel keeps the focus.
                if (w.menuPosted()) return;
                _ = a.uint();
                const win = w.topOfSurface(a.uint()) orelse return;
                w.push(.{ .focus = .{ .window = win, .focused = false } });
                if (w.a11y) |b| b.activate(win, false);
            },
            3 => {
                const serial = a.uint();
                _ = a.uint();
                const key = a.uint();
                const pressed = a.uint() == 1;
                w.last_serial = serial;
                if (pressed) @atomicStore(u32, &w.press_serial, serial, .release);
                w.pushKey(key, pressed, false);
                if (pressed) {
                    // A key that has repeat starts the repeat. A modifier key has none.
                    const has_repeat = if (w.keymap) |*km| km.repeats(key + 8) else false;
                    if (has_repeat) {
                        w.repeat_key = key;
                        w.repeat_at_us = nowUs() + @as(i64, w.repeat_delay) * 1000;
                    }
                } else if (w.repeat_key == key) w.repeat_key = null;
            },
            4 => {
                _ = a.uint();
                const depressed = a.uint();
                const latched = a.uint();
                const locked = a.uint();
                w.group = a.uint();
                w.mod_mask = depressed | latched | locked;
                const km = if (w.keymap) |*k| k else return;
                const eff = km.effective(w.mod_mask);
                w.lock.lock();
                defer w.lock.unlock();
                w.mods = .{
                    .shift = eff & 1 != 0,
                    .lock = eff & 2 != 0,
                    .control = eff & 4 != 0,
                    .mod1 = eff & 8 != 0,
                    .mod4 = eff & 64 != 0,
                };
            },
            5 => {
                w.repeat_rate = a.int();
                w.repeat_delay = a.int();
            },
            else => {},
        }
    }

    fn pushKey(w: *Wayland, key: u32, pressed: bool, repeat: bool) void {
        const km = if (w.keymap) |*k| k else return;
        const win = w.key_win orelse w.window orelse return;
        const code = key + 8;
        const sym = km.symbol(code, w.mod_mask, w.group);
        const mods = w.currentMods();
        var e: Event = .{ .key = .{
            .window = win,
            .keysym = sym,
            .keycode = code,
            .pressed = pressed,
            .repeat = repeat,
            .mods = mods,
            .time_ms = timeMs(),
        } };
        if (pressed) {
            var buf: [8]u8 = undefined;
            const t = xkb.text(sym, mods.control, mods.mod1, &buf);
            @memcpy(e.key.text[0..t.len], t);
            e.key.text_len = @intCast(t.len);
        }
        w.push(e);
    }

    // ---- The clipboard ----

    fn destroyOffer(w: *Wayland, id: u32) void {
        // Request 2 of wl_data_offer is destroy.
        w.req(id, 2, .{});
        w.conn.forget(id);
    }

    fn onDataDevice(w: *Wayland, op: u16, a: *wire.Args) void {
        switch (op) {
            0 => {
                const id = a.uint();
                w.offers.append(w.gpa, .{ .id = id }) catch w.destroyOffer(id);
            },
            1 => w.onDragEnter(a),
            3 => if (w.drag_offer != 0) {
                _ = a.uint();
                const x = a.fixed();
                const y = a.fixed();
                w.dragMove(x, y);
            },
            // The offer of a drag ends with leave or drop.
            2 => {
                w.leaveDrag();
                w.drag_offer = 0;
                w.dropOffers(null);
            },
            4 => {
                // A drop with no data for the core ends as a leave.
                if (w.drag_offer != 0 and w.onDrop()) w.drag_inside = false;
                w.leaveDrag();
                w.drag_offer = 0;
                w.dropOffers(null);
            },
            5 => {
                const id = a.uint();
                if (w.selection) |s| if (s.id != id) w.destroyOffer(s.id);
                w.selection = null;
                for (w.offers.items) |o| if (o.id == id) {
                    w.selection = o;
                };
                w.dropOffers(id);
            },
            else => {},
        }
    }

    // ---- Drops from other apps ----

    fn vDropTypes(ptr: *anyopaque, win: *Window, types: plat.DropTypes) void {
        const w = self(ptr);
        if (popOf(win) != null) return;
        w.drop_types = types;
    }

    fn vSetDropTest(ptr: *anyopaque, hook: plat.DropTest) void {
        self(ptr).drop_test = hook;
    }

    /// A drag enters a surface: keep its offer. The first point gives the
    /// answer.
    fn onDragEnter(w: *Wayland, a: *wire.Args) void {
        const serial = a.uint();
        const surface = a.uint();
        const x = a.fixed();
        const y = a.fixed();
        const id = a.uint();
        w.drag_offer = 0;
        w.drag_mime = null;
        w.leaveDrag();
        if (id == 0) return;
        const offer = for (w.offers.items) |o| {
            if (o.id == id) break o;
        } else return;
        if (surface != w.surface) {
            w.req(id, 0, .{ serial, wire.Str{ .s = null } });
            return;
        }
        w.drag_offer = id;
        w.drag_serial = serial;
        w.drag_uris = offer.uris;
        w.drag_text = offer.text_type;
        w.acceptDrag();
        w.dragMove(x, y);
    }

    /// The MIME type to read for a target of the types `want`: the
    /// uri-list for files, else the best text type, else the uri-list,
    /// whose URIs become the text.
    fn dragMime(uris: bool, text_type: ?usize, want: plat.DropTypes) ?[]const u8 {
        if (want.files and uris) return "text/uri-list";
        if (!want.text) return null;
        if (text_type) |rank| return text_types[rank];
        return if (uris) "text/uri-list" else null;
    }

    /// A drag at a point of the main window: accept the type of the drop
    /// target there, or none, and give the drop event.
    fn dragMove(w: *Wayland, x: f32, y: f32) void {
        const win = w.window orelse return;
        const offer: plat.DropTypes = .{ .files = w.drag_uris, .text = w.drag_uris or w.drag_text != null };
        w.drag_at = .{ x, y };
        w.drag_want = if (w.drop_test) |t| t.call(t.ctx, win, x, y, offer) else w.drop_types;
        const mime = dragMime(w.drag_uris, w.drag_text, w.drag_want);
        const same = if (mime) |m| (if (w.drag_mime) |o| std.mem.eql(u8, m, o) else false) else w.drag_mime == null;
        w.drag_mime = mime;
        if (!same) w.acceptDrag();
        if (mime != null) {
            w.push(.{ .drop = .{ .window = win, .phase = if (w.drag_inside) .over else .enter, .x = x, .y = y, .offers_files = offer.files, .offers_text = offer.text } });
        } else if (w.drag_inside) {
            w.push(.{ .drop = .{ .window = win, .phase = .leave } });
        }
        w.drag_inside = mime != null;
    }

    /// Sends `accept` with the MIME type of the target, or with none, and
    /// from version 3 the action copy (1) or no action. A drag of this
    /// app can also move (2), and the compositor gives a copy when the
    /// source offers no move. Another app deletes its data after a move,
    /// and a drop script cannot say that it wants that.
    fn acceptDrag(w: *Wayland) void {
        w.req(w.drag_offer, 0, .{ w.drag_serial, wire.Str{ .s = w.drag_mime } });
        const own = w.out_source != 0;
        const actions: u32 = if (w.drag_mime == null) 0 else if (own) 3 else 1;
        if (w.data_version >= 3) w.req(w.drag_offer, 4, .{ actions, if (actions == 3) 2 else actions });
        w.flush();
    }

    /// The end of a drag over the window: a `leave` when the core has an
    /// `enter`.
    fn leaveDrag(w: *Wayland) void {
        if (w.drag_inside) if (w.window) |win| w.push(.{ .drop = .{ .window = win, .phase = .leave } });
        w.drag_inside = false;
    }

    /// Reads the data of a drop through a pipe and gives the drop event.
    /// False when the source gave no data, or not all of it in time.
    fn onDrop(w: *Wayland) bool {
        const win = w.window orelse return false;
        const mime = w.drag_mime orelse return false;
        // One batch can have two drops: the core does not have the data of
        // the first one yet, so the second one fails.
        for (w.events.items) |ev| if (ev == .drop and ev.drop.phase == .drop) return false;
        var fds: [2]i32 = .{ -1, -1 };
        if (@as(isize, @bitCast(linux.pipe2(&fds, .{ .CLOEXEC = true }))) < 0) return false;
        defer _ = linux.close(fds[0]);
        // The send closes the write end after the flush.
        if (w.out_source == 0) {
            w.req(w.drag_offer, 1, .{ wire.Str{ .s = mime }, wire.Fd{ .fd = fds[1] } });
            w.flush();
        }
        var data: std.ArrayListUnmanaged(u8) = .empty;
        defer data.deinit(w.gpa);
        var buf: [4096]u8 = undefined;
        // A drop of a drag of this app: this thread is the source, so the
        // data cannot come through the pipe.
        if (w.out_source != 0) {
            _ = linux.close(fds[1]);
            data.appendSlice(w.gpa, if (std.mem.eql(u8, mime, "text/uri-list")) w.out_uris else w.out_text) catch return false;
        } else {
            // The read blocks the event loop, so it has a limit in all.
            const end = nowUs() + drop_total_us;
            while (true) {
                const left = @min(end - nowUs(), 2_000_000);
                if (left <= 0) return false;
                var pfd = [1]linux.pollfd{.{ .fd = fds[0], .events = linux.POLL.IN, .revents = 0 }};
                if (@as(isize, @bitCast(linux.poll(&pfd, 1, @intCast(@divFloor(left + 999, 1000))))) <= 0) return false;
                const rc = linux.read(fds[0], &buf, buf.len);
                if (@as(isize, @bitCast(rc)) < 0) return false;
                if (rc == 0) break;
                if (data.items.len + rc > 64 << 20) return false;
                data.appendSlice(w.gpa, buf[0..rc]) catch return false;
            }
        }
        if (w.data_version >= 3) w.req(w.drag_offer, 3, .{});
        var files = std.mem.eql(u8, mime, "text/uri-list");
        var got = (if (files) portal.uriListPaths(w.gpa, data.items) else w.gpa.dupe(u8, data.items)) catch return false;
        // Links with no file: the URIs as text, for a target of text.
        if (files and (got.len == 0 or !w.drag_want.files) and w.drag_want.text) {
            w.gpa.free(got);
            got = portal.uriListText(w.gpa, data.items) catch return false;
            files = false;
        }
        // The core can have the event of the last drop in its queue while
        // a nested poll reads this one: its data stays for one more drop.
        w.gpa.free(w.drop_prev);
        w.drop_prev = w.drop_data;
        w.drop_data = got;
        w.push(.{ .drop = .{
            .window = win,
            .phase = .drop,
            .x = w.drag_at[0],
            .y = w.drag_at[1],
            .files = if (files) got else "",
            .text = if (files) "" else got,
        } });
        return true;
    }

    // ---- Drags out of a window ----

    /// Runs a drag of files or text to its end. The drag needs the serial of
    /// the press that holds the pointer, so a script starts it from a
    /// binding of a button motion.
    fn vDragStart(ptr: *anyopaque, win: *Window, d: plat.DragData) plat.DragAction {
        const w = self(ptr);
        // Version 3 has the actions and the end of a drop.
        if (w.data_device == 0 or w.data_version < 3 or w.out_source != 0) return .none;
        const serial = @atomicLoad(u32, &w.press_serial, .acquire);
        const surface = if (popOf(win)) |p| p.surface else w.surface;
        if (serial == 0 or surface == 0) return .none;
        var uris: std.ArrayListUnmanaged(u8) = .empty;
        for (d.files) |f| {
            portal.appendFileUri(w.gpa, &uris, f) catch return .none;
            uris.appendSlice(w.gpa, "\r\n") catch return .none;
        }
        w.out_uris = uris.toOwnedSlice(w.gpa) catch return .none;
        w.out_text = d.text;
        w.out_action = 0;
        w.out_done = false;
        defer {
            w.gpa.free(w.out_uris);
            w.out_uris = &.{};
            w.out_text = "";
        }
        // Event 1 (send) has a file descriptor.
        const src = w.new(I.data_source, .main, 2) catch return .none;
        w.out_source = src;
        w.req(w.data_mgr, 0, .{src});
        if (d.files.len > 0) w.req(src, 0, .{wire.Str{ .s = "text/uri-list" }});
        if (d.text.len > 0) for (text_types) |t| w.req(src, 0, .{wire.Str{ .s = t }});
        // Request 2: set_actions, copy (1) and move (2).
        w.req(src, 2, .{@as(u32, if (d.allow_move) 3 else 1)});
        // Request 0 of wl_data_device: start_drag(source, origin, icon, serial).
        w.req(w.data_device, 0, .{ src, surface, @as(u32, 0), serial });
        w.flush();
        while (!w.out_done) {
            w.dispatchMain();
            if (w.out_done) break;
            _ = w.readWait(100) catch break;
        }
        w.destroy(src, 1);
        w.out_source = 0;
        // The compositor keeps the release of the button for the drag: the
        // window gets it here, so that the core has no held button.
        w.lock.lock();
        const held = w.buttons;
        w.buttons = 0;
        w.lock.unlock();
        for (0..3) |i| if (held & (@as(u8, 1) << @intCast(i)) != 0) {
            w.push(.{ .button = .{ .window = win, .button = @intCast(i + 1), .pressed = false, .x = w.px, .y = w.py, .mods = w.currentMods(), .time_ms = timeMs() } });
        };
        return switch (w.out_action) {
            1 => .copy,
            // As on X11: a move that the drag did not offer is a copy.
            2 => if (d.allow_move) .move else .copy,
            else => .none,
        };
    }

    /// The events of the source of a drag out of a window.
    fn onDragSource(w: *Wayland, op: u16, a: *wire.Args) void {
        switch (op) {
            1 => {
                const mime = a.string() orelse "";
                const fd = a.fd();
                if (fd < 0) return;
                defer _ = linux.close(fd);
                const data = if (std.mem.eql(u8, mime, "text/uri-list")) w.out_uris else w.out_text;
                var off: usize = 0;
                while (off < data.len) {
                    const rc = linux.write(fd, data[off..].ptr, data.len - off);
                    if (@as(isize, @bitCast(rc)) <= 0) break;
                    off += rc;
                }
            },
            // cancelled: no target took the drop. wlroots also sends it
            // after dnd_finished, when the drag ends.
            2 => {
                if (!w.out_done) w.out_action = 0;
                w.out_done = true;
            },
            // dnd_finished: the target read the data.
            4 => w.out_done = true,
            // action: the action that the compositor chose.
            5 => w.out_action = a.uint(),
            else => {},
        }
    }

    /// Destroys the offers that wait, except one.
    fn dropOffers(w: *Wayland, keep: ?u32) void {
        for (w.offers.items) |o| if (keep == null or o.id != keep.?) w.destroyOffer(o.id);
        w.offers.clearRetainingCapacity();
    }

    fn onOfferType(w: *Wayland, id: u32, mime: []const u8) void {
        if (std.mem.eql(u8, mime, "text/uri-list")) {
            for (w.offers.items) |*o| if (o.id == id) {
                o.uris = true;
            };
            return;
        }
        const rank = for (text_types, 0..) |t, i| {
            if (std.mem.eql(u8, t, mime)) break i;
        } else return;
        for (w.offers.items) |*o| if (o.id == id) {
            if (o.text_type == null or rank < o.text_type.?) o.text_type = rank;
        };
    }

    fn onSource(w: *Wayland, id: u32, op: u16, a: *wire.Args) void {
        if (id == w.out_source) return w.onDragSource(op, a);
        switch (op) {
            1 => {
                _ = a.string();
                const fd = a.fd();
                if (fd < 0) return;
                defer _ = linux.close(fd);
                var off: usize = 0;
                while (off < w.source_text.len) {
                    const rc = linux.write(fd, w.source_text[off..].ptr, w.source_text.len - off);
                    if (@as(isize, @bitCast(rc)) <= 0) break;
                    off += rc;
                }
            },
            2 => {
                w.destroy(id, 1);
                if (w.source == id) w.source = 0;
            },
            else => {},
        }
    }

    fn vClipboardSet(ptr: *anyopaque, typ: []const u8, data: []const u8) void {
        const w = self(ptr);
        if (!std.mem.eql(u8, typ, "STRING") or w.data_device == 0) return;
        const copy = w.gpa.dupe(u8, data) catch return;
        w.gpa.free(w.source_text);
        w.source_text = copy;
        if (w.source != 0) w.destroy(w.source, 1);
        // Event 1 (send) has a file descriptor.
        w.source = w.new(I.data_source, .main, 2) catch return;
        w.req(w.data_mgr, 0, .{w.source});
        for (text_types) |t| w.req(w.source, 0, .{wire.Str{ .s = t }});
        w.setSelection();
        w.flush();
    }

    fn setSelection(w: *Wayland) void {
        const serial = @max(w.last_serial, @atomicLoad(u32, &w.press_serial, .acquire));
        w.selection_waits = serial == 0;
        w.req(w.data_device, 1, .{ w.source, serial });
    }

    fn vClipboardGet(ptr: *anyopaque, gpa: std.mem.Allocator, typ: []const u8) ?[]u8 {
        const w = self(ptr);
        if (!std.mem.eql(u8, typ, "STRING")) return null;
        w.dispatchMain();
        // The selection of this client: the core has the data.
        if (w.source != 0) return null;
        const offer = w.selection orelse return null;
        const rank = offer.text_type orelse return null;
        var fds: [2]i32 = .{ -1, -1 };
        if (@as(isize, @bitCast(linux.pipe2(&fds, .{ .CLOEXEC = true }))) < 0) return null;
        defer _ = linux.close(fds[0]);
        // The send closes the write end after the flush.
        w.req(offer.id, 1, .{ wire.Str{ .s = text_types[rank] }, wire.Fd{ .fd = fds[1] } });
        w.flush();
        var out: std.ArrayListUnmanaged(u8) = .empty;
        var buf: [4096]u8 = undefined;
        while (out.items.len < 64 << 20) {
            var pfd = [1]linux.pollfd{.{ .fd = fds[0], .events = linux.POLL.IN, .revents = 0 }};
            if (@as(isize, @bitCast(linux.poll(&pfd, 1, 1000))) <= 0) break;
            const rc = linux.read(fds[0], &buf, buf.len);
            if (@as(isize, @bitCast(rc)) <= 0) break;
            out.appendSlice(gpa, buf[0..rc]) catch break;
        }
        return out.toOwnedSlice(gpa) catch null;
    }

    // ---- The text of an input method ----

    fn vTextInput(ptr: *anyopaque, win: *Window, on: bool, rect: geom.Rect) void {
        const w = self(ptr);
        if (w.text_input == 0 or win != (w.key_win orelse w.window)) return;
        if (on) {
            w.req(w.text_input, 1, .{});
            w.req(w.text_input, 6, .{ rect.x, rect.y, @max(rect.w, 1), @max(rect.h, 1) });
            w.sendSurrounding();
        } else w.req(w.text_input, 2, .{});
        w.req(w.text_input, 7, .{});
        w.flush();
    }

    fn vTextContext(ptr: *anyopaque, win: *Window, before: []const u8, after: []const u8) void {
        const w = self(ptr);
        if (w.text_input == 0 or win != (w.key_win orelse w.window)) return;
        w.ime_ctx.clearRetainingCapacity();
        w.ime_ctx.appendSlice(w.gpa, before) catch return;
        w.ime_ctx.appendSlice(w.gpa, after) catch {
            w.ime_ctx.clearRetainingCapacity();
            return;
        };
        w.ime_ctx_at = before.len;
        w.sendSurrounding();
        w.req(w.text_input, 7, .{});
        w.flush();
    }

    /// `set_surrounding_text` with the copy of `textContext`; the cursor
    /// and the anchor are at the same byte: no selection.
    fn sendSurrounding(w: *Wayland) void {
        const at: i32 = @intCast(w.ime_ctx_at);
        w.req(w.text_input, 3, .{ wire.Str{ .s = w.ime_ctx.items }, at, at });
    }

    fn onTextInput(w: *Wayland, op: u16, a: *wire.Args) void {
        switch (op) {
            2 => {
                const t = a.string() orelse "";
                const begin = a.int();
                w.ime_preedit.clearRetainingCapacity();
                w.ime_preedit.appendSlice(w.gpa, t) catch {};
                w.ime_caret = if (begin >= 0) @intCast(@min(begin, @as(i32, @intCast(t.len)))) else @intCast(t.len);
                w.ime_has_preedit = true;
            },
            3 => {
                const t = a.string() orelse "";
                w.ime_commit.appendSlice(w.gpa, t) catch {};
                w.ime_has_commit = true;
            },
            4 => {
                w.ime_del_before = a.uint();
                w.ime_del_after = a.uint();
            },
            5 => {
                const win = w.key_win orelse w.window orelse return;
                // The order of text-input-v3 at a done: the delete of the
                // text around the cursor comes before the commit.
                if (w.ime_del_before != 0 or w.ime_del_after != 0) {
                    const n = deleteChars(w.ime_ctx.items, w.ime_ctx_at, w.ime_del_before, w.ime_del_after);
                    w.ime_del_before = 0;
                    w.ime_del_after = 0;
                    if (n.before != 0 or n.after != 0)
                        w.push(.{ .delete_surrounding = .{ .window = win, .before = n.before, .after = n.after } });
                }
                // The texts of the events stay in `ime_out` until the next `done`.
                if (w.ime_has_commit) {
                    w.ime_out[1].clearRetainingCapacity();
                    w.ime_out[1].appendSlice(w.gpa, w.ime_commit.items) catch {};
                    w.push(.{ .commit = .{ .window = win, .text = w.ime_out[1].items } });
                }
                // A done with no preedit string ends the composition.
                w.ime_out[0].clearRetainingCapacity();
                if (w.ime_has_preedit) w.ime_out[0].appendSlice(w.gpa, w.ime_preedit.items) catch {};
                w.push(.{ .preedit = .{ .window = win, .text = w.ime_out[0].items, .caret = if (w.ime_has_preedit) w.ime_caret else 0 } });
                w.ime_commit.clearRetainingCapacity();
                w.ime_preedit.clearRetainingCapacity();
                w.ime_has_commit = false;
                w.ime_has_preedit = false;
            },
            else => {},
        }
    }

    /// The characters in `before` bytes before the cursor and `after`
    /// bytes after it, in the text around the cursor. A count past the
    /// copy stops at its end; a count that ends inside a character takes
    /// that character.
    pub fn deleteChars(text: []const u8, at: usize, before: u32, after: u32) struct { before: u32, after: u32 } {
        var lo = at -| @min(before, at);
        while (lo > 0 and text[lo] & 0xc0 == 0x80) lo -= 1;
        var hi = @min(text.len, at + after);
        while (hi < text.len and text[hi] & 0xc0 == 0x80) hi += 1;
        return .{ .before = countChars(text[lo..at]), .after = countChars(text[at..hi]) };
    }

    fn countChars(s: []const u8) u32 {
        var n: u32 = 0;
        for (s) |c| if (c & 0xc0 != 0x80) {
            n += 1;
        };
        return n;
    }

    // ---- Drawing with the CPU renderer into shared memory ----

    fn onRelease(w: *Wayland, id: u32) void {
        if (vk_on) for (w.gbufs) |b| if (b) |gb| if (gb.buffer == id) {
            @atomicStore(bool, &gb.busy, false, .release);
            return;
        };
        for (w.bufs) |b| if (b) |buf| if (buf.buffer == id) {
            @atomicStore(bool, &buf.busy, false, .release);
            return;
        };
        w.lock.lock();
        defer w.lock.unlock();
        for (w.pops.items) |p| for (p.bufs) |b| if (b) |buf| if (buf.buffer == id) {
            @atomicStore(bool, &buf.busy, false, .release);
            return;
        };
    }

    fn freeBuf(w: *Wayland, b: *Buf) void {
        w.destroy(b.buffer, 0);
        if (b.data.len > 0) _ = linux.munmap(b.data.ptr, b.data.len);
        w.gpa.destroy(b);
    }

    fn makeBuf(w: *Wayland, width: u32, height: u32, format: u32) !*Buf {
        const size: usize = @as(usize, width) * height * 4;
        const rc = linux.memfd_create("ztk-shm", linux.MFD.CLOEXEC);
        if (@as(isize, @bitCast(rc)) < 0) return error.ShmFailed;
        const fd: i32 = @intCast(rc);
        if (@as(isize, @bitCast(linux.ftruncate(fd, @intCast(size)))) < 0) {
            _ = linux.close(fd);
            return error.ShmFailed;
        }
        // POPULATE maps each page now: the first copy into a new buffer of
        // 1877 by 2115 pixels took 10 to 15 ms in page faults.
        const map = linux.mmap(null, size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED, .POPULATE = true }, fd, 0);
        if (@as(isize, @bitCast(map)) < 0) {
            _ = linux.close(fd);
            return error.ShmFailed;
        }
        const b = try w.gpa.create(Buf);
        b.* = .{ .owner = w, .width = width, .height = height, .data = @as([*]align(4096) u8, @ptrFromInt(map))[0..size] };
        const pool = try w.new(I.shm_pool, .main, 0);
        // The send closes the descriptor after the flush.
        w.req(w.shm, 0, .{ pool, wire.Fd{ .fd = fd }, @as(i32, @intCast(size)) });
        b.buffer = try w.new(I.buffer, .main, 0);
        w.req(pool, 0, .{ b.buffer, @as(i32, 0), @as(i32, @intCast(width)), @as(i32, @intCast(height)), @as(i32, @intCast(width * 4)), format });
        w.destroy(pool, 1);
        return b;
    }

    fn freeBufferFor(w: *Wayland, bufs: *[2]?*Buf, width: u32, height: u32, format: u32) !*Buf {
        for (bufs) |*slot| {
            if (slot.*) |b| {
                if (@atomicLoad(bool, &b.busy, .acquire)) continue;
                if (b.width == width and b.height == height) return b;
                freeBuf(w, b);
                slot.* = null;
            }
        }
        for (bufs) |*slot| if (slot.* == null) {
            slot.* = try w.makeBuf(width, height, format);
            return slot.*.?;
        };
        // Both buffers are busy: wait for a release.
        var spins: u32 = 0;
        while (spins < 100) : (spins += 1) {
            try w.roundtrip();
            for (bufs) |*slot| if (slot.*) |b| if (!@atomicLoad(bool, &b.busy, .acquire)) {
                if (b.width == width and b.height == height) return b;
                freeBuf(w, b);
                slot.* = try w.makeBuf(width, height, format);
                return slot.*.?;
            };
        }
        return error.NoFreeBuffer;
    }

    fn vTarget(ptr: *anyopaque, win: *Window) Target {
        if (popOf(win)) |p| return .{ .ctx = p, .draw = drawPopup, .maps = true };
        return .{ .ctx = self(ptr), .draw = drawFrame, .maps = true };
    }

    /// Draws one frame into a shared memory buffer. The draw reads the
    /// events of the UI queue (in `roundtrip`), so this target runs in
    /// `inline_draw` mode.
    fn drawFrame(ctx: *anyopaque, frame: *const Frame) anyerror!void {
        const w: *Wayland = @ptrCast(@alignCast(ctx));
        const win = w.window orelse return;
        for (frame.patches.items) |p| try w.atlas.applyPatch(p);
        const scene = &frame.scene;
        const surface = w.surface;
        if (surface == 0) return;
        w.draw_size = .{ .w = frame.logical_w, .h = frame.logical_h };
        if (vk_on) if (w.gpu) |v| {
            v.syncExternals(&w.atlas);
            if (w.drawGpu(v, win, scene)) return else |e| w.stopGpu(e);
        };
        try w.drawCpu(win, scene, frame.patches.items);
    }

    /// The CPU path of the main window (`render/cpuframe.zig`): the draw
    /// of the damage into the back image, and the copy into a free shm
    /// buffer.
    fn drawCpu(w: *Wayland, win: *Window, scene: *const Scene, patches: []const scene_mod.AtlasPatch) !void {
        const t0 = nowUs();
        const drawn = try w.back.draw(w.gpa, scene, &w.atlas, patches);
        // A configure that waits for its ack gets a commit with the same picture.
        if (drawn.damage.n == 0 and w.ack_serial == 0) return;
        const t1 = nowUs();
        const format = if (w.shm_xbgr) shm_xbgr8888 else shm_xrgb8888;
        const buf = try w.freeBufferFor(&w.bufs, scene.width, scene.height, format);
        const t2 = nowUs();
        const copy = w.back.copy(buf.data, &buf.seq, w.shm_xbgr);
        w.last_image = null;
        @atomicStore(bool, &buf.busy, true, .release);
        const t3 = nowUs();
        w.commit(win, buf.buffer, scene.width, scene.height, drawn.damage.items());
        if (renderDebug()) std.debug.print("ztk: cpu frame {d}x{d}, {d} quads, damage {d} rects {d} px, {d} threads: draw {d} us, buffer wait {d} us, copy {d} px {d} us, commit {d} us\n", .{
            scene.width, scene.height, scene.quads.items.len, drawn.damage.n, drawn.damage.pixels(), drawn.threads, t1 - t0, t2 - t1, copy.pixels(), t3 - t2, nowUs() - t3,
        });
    }

    /// Attaches a buffer to the main surface with its scale and damage, and
    /// commits it. No damage range means the whole buffer.
    fn commit(w: *Wayland, win: *Window, buffer: u32, width: u32, height: u32, damage: []const renderer.Rect) void {
        const surface = w.surface;
        // The size that the frame was drawn for: a configure that came
        // after the draw started gets its own frame.
        const size = if (w.draw_size.w > 0 and w.draw_size.h > 0) w.draw_size else win.size;
        if (w.ack_serial != 0) {
            const match = size.w == w.ack_size.w and size.h == w.ack_size.h;
            // A frame of another size three times (the app keeps a
            // size of its own): the ack goes now, so the resize goes on.
            w.ack_misses +|= @intFromBool(!match);
            if (match or w.ack_misses > 2) {
                w.req(w.xdg_surface, 4, .{w.ack_serial});
                w.ack_serial = 0;
            }
        }
        w.setGeometry(&w.csd, w.xdg_surface, size);
        // The scale: a viewport for the fractional scale, or the integer buffer scale.
        if (w.viewport != 0) {
            w.req(w.viewport, 2, .{ size.w, size.h });
        } else if (w.compositor_version >= 3) {
            w.req(surface, 8, .{@as(i32, @intCast(w.int_scale))});
        }
        w.req(surface, 1, .{ buffer, @as(i32, 0), @as(i32, 0) });
        @atomicStore(bool, &w.csd.shown, true, .release);
        for (damage) |d| w.req(surface, 9, .{ d[0], d[1], d[2] - d[0], d[3] - d[1] });
        if (damage.len == 0) {
            w.req(surface, 9, .{ @as(i32, 0), @as(i32, 0), @as(i32, @intCast(width)), @as(i32, @intCast(height)) });
        }
        w.req(surface, 6, .{});
        w.frames_committed += 1;
        w.flush();
    }

    // ---- The portals ----

    /// The address of the session bus: DBUS_SESSION_BUS_ADDRESS, or the
    /// file `bus` in the runtime folder.
    fn busAddress(w: *Wayland, buf: []u8) []const u8 {
        return w.opts.bus_address orelse blk: {
            const dir = w.opts.runtime_dir orelse "";
            break :blk std.fmt.bufPrint(buf, "unix:path={s}/bus", .{dir}) catch "";
        };
    }

    /// The session bus, opened once. A failure prints its cause once.
    fn sessionBus(w: *Wayland) ?*dbus.Conn {
        if (w.bus) |b| return b;
        if (w.bus_failed) return null;
        var buf: [300]u8 = undefined;
        w.bus = dbus.Conn.connect(w.gpa, w.busAddress(&buf)) catch |e| {
            w.bus_failed = true;
            std.debug.print("ztk: no session bus, so ztk draws the file dialogs: {s}\n", .{@errorName(e)});
            return null;
        };
        if (w.settings_watch) w.bus.?.addMatch(portal.setting_rule) catch {};
        return w.bus;
    }

    /// A connection of its own for a startup read of settings, with the
    /// deadline of the budget on each wait; null when the budget is spent.
    /// It is not the shared bus, so a cut read harms no other user of it.
    fn startupBus(w: *Wayland) ?*dbus.Conn {
        const end = w.startup.begin() orelse return null;
        var buf: [300]u8 = undefined;
        const c = dbus.Conn.connectWith(w.gpa, w.busAddress(&buf), .{ .deadline_us = end }) catch |e| {
            w.startup.finish(e == error.Timeout);
            w.watchSettings(false);
            return null;
        };
        c.deadline_us = end;
        return c;
    }

    /// Ends a startup read: closes its connection, and watches
    /// `SettingChanged` on the shared bus, now or when it connects. After
    /// a read in time it connects the shared bus, which adds the match.
    fn endStartupRead(w: *Wayland, c: *dbus.Conn) void {
        const ok = !c.timed_out;
        w.startup.finish(c.timed_out);
        c.deinit();
        w.watchSettings(ok);
    }

    /// Watches `SettingChanged` once: on the shared bus now, or when it
    /// connects. `connect` connects it now.
    fn watchSettings(w: *Wayland, connect: bool) void {
        if (w.settings_watch) return;
        w.settings_watch = true;
        if (w.bus) |bus| {
            bus.addMatch(portal.setting_rule) catch {};
        } else if (connect) {
            _ = w.sessionBus();
        }
    }

    /// Whether the session bus has the desktop portal, running or activatable.
    fn portalFiles(w: *Wayland) bool {
        const bus = w.sessionBus() orelse return false;
        return hasName(w.gpa, bus, "NameHasOwner", "org.freedesktop.portal.Desktop") or hasName(w.gpa, bus, "ListActivatableNames", "org.freedesktop.portal.Desktop");
    }

    fn hasName(gpa: std.mem.Allocator, bus: *dbus.Conn, member: []const u8, name: []const u8) bool {
        var b: dbus.Writer = .{ .gpa = gpa };
        defer b.deinit();
        const ask = std.mem.eql(u8, member, "NameHasOwner");
        if (ask) b.string(name);
        const reply = bus.call(.{ .destination = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = member, .signature = if (ask) "s" else "", .body = b.bytes() catch return false }, 2000) catch return false;
        defer reply.deinit(gpa);
        var r = reply.reader();
        if (ask) return r.boolean() catch false;
        const end = r.beginArray(4) catch return false;
        while (r.pos < end) {
            const n = r.string() catch return false;
            if (std.mem.eql(u8, n, name)) return true;
        }
        return false;
    }

    /// Reads one message of the session bus, and the signals that waited.
    /// A change of the setting for less motion, of the color scheme, or of
    /// the accent color gives an appearance event.
    fn onBus(w: *Wayland) void {
        const bus = w.bus orelse return;
        if (bus.read(100)) |m| {
            if (m.type == .signal) bus.pending.append(w.gpa, m) catch m.deinit(w.gpa) else bus.other(m);
        } else |e| {
            if (e != error.Timeout) {
                bus.deinit();
                w.bus = null;
                return;
            }
        }
        if (w.tray) |*t| w.onTray(bus, t);
        // A screen reader that starts turns the bridge on.
        var j: usize = 0;
        while (j < bus.pending.items.len) {
            const m = bus.pending.items[j];
            if (!std.mem.eql(u8, m.member, "PropertiesChanged") or !std.mem.eql(u8, m.path, "/org/a11y/bus")) {
                j += 1;
                continue;
            }
            _ = bus.pending.orderedRemove(j);
            defer m.deinit(w.gpa);
            if (atspi.statusOn(m.body)) w.startA11y();
        }
        var k: usize = 0;
        while (k < bus.pending.items.len) {
            const m = bus.pending.items[k];
            if (!std.mem.eql(u8, m.member, "SettingChanged")) {
                k += 1;
                continue;
            }
            _ = bus.pending.orderedRemove(k);
            defer m.deinit(w.gpa);
            if (portal.motionChange(m.body)) |v| if (w.less_motion != v) {
                w.less_motion = v;
                if (w.window) |win| w.push(.{ .appearance = .{ .window = win } });
            };
            // A title bar key paints the bars again with the new settings.
            if (portal.titlebarChange(&w.tb_prefs, m.body)) {
                if (w.window) |win| w.push(.{ .resize = .{ .window = win, .size = win.size } });
                for (w.pops.items) |p| if (p.top) w.push(.{ .resize = .{ .window = p.win, .size = p.win.size } });
            }
            if (portal.appearanceChange(m.body)) |c| {
                var look = w.look orelse portal.Look{};
                switch (c) {
                    .dark => |d| look.dark = d,
                    .accent => |a| look.accent = a,
                    .contrast => |v| look.contrast = v,
                    .text_scale => |v| look.text_scale = v,
                    .font => |f| look.font = f.over(look.font),
                }
                w.look = look;
                if (w.window) |win| w.push(.{ .appearance = .{ .window = win } });
            }
        }
    }

    // ---- The button of the app in the dock ----

    /// The progress and the badge of `ztk::taskbar`, as an `Update` signal
    /// of the Unity launcher API.
    fn vTaskbarSet(ptr: *anyopaque, _: *Window, state: plat.Taskbar) void {
        const w = self(ptr);
        w.taskbar = state;
        w.sendLauncher();
    }

    /// A request for attention: `urgent` until the window has the focus.
    /// The dock shows both kinds of request in the same way. An app with
    /// the keyboard makes no request.
    fn vAttention(ptr: *anyopaque, _: *Window, _: bool) void {
        const w = self(ptr);
        if (w.has_keyboard) return;
        w.urgent = true;
        w.sendLauncher();
    }

    fn sendLauncher(w: *Wayland) void {
        const bus = w.sessionBus() orelse return;
        launcher.send(w.gpa, bus, w.opts.app_id, w.taskbar, w.urgent) catch {};
    }

    // ---- Screen readers ----

    /// The hook of the core for the accessible nodes. The bridge starts
    /// when a screen reader asks for accessibility, at once or later.
    fn vSetAccessTree(ptr: *anyopaque, hook: plat.AccessTree) void {
        const w = self(ptr);
        w.access_hook = hook;
        w.startA11y();
    }

    fn vAccessFocus(ptr: *anyopaque, win: *Window, id: u64) void {
        const w = self(ptr);
        if (w.a11y) |b| b.focus(win, id);
    }

    fn vAccessChanged(ptr: *anyopaque, win: *Window) void {
        if (self(ptr).a11y) |b| b.changed(win);
    }

    fn vAnnounce(ptr: *anyopaque, win: *Window, text: []const u8, politeness: plat.Politeness) void {
        const w = self(ptr);
        if (w.a11y) |b| b.announce(win, text, politeness);
    }

    /// Starts the AT-SPI bridge when `org.a11y.Status` asks for it, or with
    /// `Options.accessibility`. Without the request it watches the status.
    fn startA11y(w: *Wayland) void {
        if (w.a11y != null) return;
        const hook = w.access_hook orelse return;
        const bus = w.sessionBus() orelse return;
        if (!w.opts.accessibility and !atspi.enabled(w.gpa, bus)) {
            if (!w.a11y_watch) {
                w.a11y_watch = true;
                bus.addMatch(atspi.status_rule) catch {};
            }
            return;
        }
        const addr = atspi.busAddress(w.gpa, bus) orelse return;
        defer w.gpa.free(addr);
        w.a11y = atspi.Bridge.start(w.gpa, addr, hook, .{ .ctx = w, .list = a11yWindows, .title = a11yTitle, .active = a11yActive }) catch |e| {
            std.debug.print("ztk: the accessibility bus failed: {s}\n", .{@errorName(e)});
            return;
        };
    }

    fn a11yTitle(ctx: *anyopaque, win: *Window) []const u8 {
        const w: *Wayland = @ptrCast(@alignCast(ctx));
        return (if (popOf(win)) |p| &p.title else &w.title).text();
    }

    fn a11yActive(ctx: *anyopaque) ?*Window {
        const w: *Wayland = @ptrCast(@alignCast(ctx));
        return if (w.has_keyboard) w.key_win orelse w.window else null;
    }

    fn a11yWindows(ctx: *anyopaque, out: *std.ArrayListUnmanaged(*Window), gpa: std.mem.Allocator) void {
        const w: *Wayland = @ptrCast(@alignCast(ctx));
        if (w.window) |win| out.append(gpa, win) catch {};
        // A popup is a part of its toplevel, whose tree has the menu.
        for (w.pops.items) |p| if (p.top) out.append(gpa, p.win) catch {};
    }

    // ---- Tray icons ----

    fn vTrayCreate(ptr: *anyopaque, _: *Window, icon: plat.TrayIcon, _: bool, tooltip: []const u8) plat.TrayId {
        const w = self(ptr);
        const bus = w.sessionBus() orelse return 0;
        if (w.tray == null) {
            w.tray = .{ .gpa = w.gpa, .app_id = w.opts.app_id };
            bus.objects = .{ .ctx = &w.tray.?, .call = sni.Tray.handle };
            bus.addMatch(sni.watcher_rule) catch {};
        }
        return w.tray.?.create(bus, linux.getpid(), icon, tooltip);
    }

    fn vTraySet(ptr: *anyopaque, id: plat.TrayId, icon: plat.TrayIcon, _: bool, tooltip: []const u8, menu: plat.MenuId) void {
        const w = self(ptr);
        const bus = w.bus orelse return;
        if (w.tray) |*t| t.set(bus, id, icon, tooltip, menu);
    }

    // The native menus of the trays only (`tray_menus`): the core draws
    // the other menus. `dbusmenu.zig` serves them to the host of the panel.

    fn vMenuSet(ptr: *anyopaque, m: *const plat.Menu) void {
        const w = self(ptr);
        const bus = w.bus orelse return;
        if (w.tray) |*t| t.menuSet(bus, m);
    }

    fn vMenuEntrySet(ptr: *anyopaque, id: plat.MenuId, index: u32, e: *const plat.MenuEntry) void {
        const w = self(ptr);
        const bus = w.bus orelse return;
        if (w.tray) |*t| t.menuEntrySet(bus, id, index, e);
    }

    fn vMenuDrop(ptr: *anyopaque, id: plat.MenuId) void {
        const w = self(ptr);
        const bus = w.bus orelse return;
        if (w.tray) |*t| t.menuDrop(bus, id);
    }

    fn vTrayDrop(ptr: *anyopaque, id: plat.TrayId) void {
        const w = self(ptr);
        const bus = w.bus orelse return;
        if (w.tray) |*t| t.drop(bus, id);
    }

    /// After a read of the bus: registers the icons with a new watcher,
    /// and gives the actions of the host as `tray` events.
    fn onTray(w: *Wayland, bus: *dbus.Conn, t: *sni.Tray) void {
        var k: usize = 0;
        while (k < bus.pending.items.len) {
            const m = bus.pending.items[k];
            if (!std.mem.eql(u8, m.member, "NameOwnerChanged")) {
                k += 1;
                continue;
            }
            _ = bus.pending.orderedRemove(k);
            defer m.deinit(w.gpa);
            if (sni.watcherCame(&m)) t.registerAll(bus);
        }
        const win = w.window orelse {
            t.actions.clearRetainingCapacity();
            t.menus.actions.clearRetainingCapacity();
            return;
        };
        for (t.actions.items) |a| w.push(.{ .tray = .{ .window = win, .id = a.id, .action = a.action } });
        t.actions.clearRetainingCapacity();
        for (t.menus.actions.items) |a| w.push(.{ .menu = .{ .window = win, .menu = a.menu, .entry = a.entry, .action = a.action } });
        t.menus.actions.clearRetainingCapacity();
    }

    /// The color scheme, the accent color, the contrast, and the size of
    /// text of the portal `org.freedesktop.portal.Settings`. With no portal
    /// or no key, the light scheme, no accent, and the defaults.
    fn vAppearance(ptr: *anyopaque) plat.Appearance {
        const w = self(ptr);
        w.readLook();
        const l = w.look orelse return .{ .dark = false };
        return .{
            .dark = l.dark,
            .accent = l.accent,
            .more_contrast = l.contrast orelse false,
            .font_scale = @floatCast(l.text_scale orelse 1),
            .reads = .{ .contrast = l.contrast != null, .text_scale = l.text_scale != null },
        };
    }

    /// Reads the settings of the portal once, and listens for changes.
    fn readLook(w: *Wayland) void {
        if (w.look_read) return;
        w.look_read = true;
        if (w.startupBus()) |c| {
            w.look = portal.appearance(w.gpa, c);
            w.tb_prefs = portal.titlebarPrefs(w.gpa, c);
            w.endStartupRead(c);
        }
    }

    /// The title bar settings of the portal.
    fn vTitlebarPrefs(ptr: *anyopaque) ?*const plat.TitlebarPrefs {
        const w = self(ptr);
        w.readLook();
        return &w.tb_prefs;
    }

    /// The font render settings of the font keys of GNOME in the portal.
    fn vFontRender(ptr: *anyopaque) @import("../text/fontrender.zig").Settings {
        const w = self(ptr);
        w.readLook();
        const l = w.look orelse return .{};
        return l.font.settings();
    }

    // ---- Global shortcuts ----

    fn vHotkeyAdd(ptr: *anyopaque, win: *Window, mods: event.Mods, sym: u32) plat.HotkeyId {
        const w = self(ptr);
        if (w.shortcuts == null) {
            var buf: [300]u8 = undefined;
            const bus = dbus.Conn.connect(w.gpa, w.busAddress(&buf)) catch |e| {
                std.debug.print("ztk: no session bus for the global shortcuts: {s}\n", .{@errorName(e)});
                return 0;
            };
            w.shortcuts = .init(w.gpa, bus, w.opts.app_id);
        }
        return w.shortcuts.?.add(win, mods, sym);
    }

    fn vHotkeyRemove(ptr: *anyopaque, id: plat.HotkeyId) void {
        const w = self(ptr);
        if (w.shortcuts) |*s| s.remove(id);
    }

    fn pushHotkey(w: *Wayland, hit: shortcuts_mod.Hit) void {
        w.push(.{ .hotkey = .{ .window = hit.window, .id = hit.id } });
    }

    /// Reads the connection of the shortcuts (`read`) or only the signals
    /// that wait. Each `Activated` signal gives a `hotkey` event. A lost
    /// connection ends the shortcuts.
    fn onShortcuts(w: *Wayland, read: bool) void {
        const s = if (w.shortcuts) |*v| v else return;
        const ok = if (read) s.onReadable(w, pushHotkey) else blk: {
            s.drain(w, pushHotkey);
            break :blk true;
        };
        if (!ok) {
            std.debug.print("ztk: the connection of the global shortcuts is lost\n", .{});
            s.deinit();
            w.shortcuts = null;
        }
    }

    fn vReducedMotion(ptr: *anyopaque) bool {
        const w = self(ptr);
        if (!w.motion_read) {
            w.motion_read = true;
            if (w.startupBus()) |c| {
                w.less_motion = portal.reducedMotion(w.gpa, c);
                w.endStartupRead(c);
            }
        }
        return w.less_motion orelse false;
    }

    /// Full screen with `xdg_toplevel.set_fullscreen` on the output of the
    /// compositor's choice, and the maximized state of `wm state zoomed`. Wayland has no request for topmost, so the
    /// backend keeps that value only.
    fn vSetWindowState(ptr: *anyopaque, win: *Window, s: plat.WindowState) void {
        const w = self(ptr);
        if (popOf(win) != null or w.toplevel == 0) return;
        if (s.fullscreen != w.win_state.fullscreen) {
            if (s.fullscreen) w.req(w.toplevel, 11, .{@as(u32, 0)}) else w.req(w.toplevel, 12, .{});
            w.flush();
        }
        // `set_maximized` 9 and `unset_maximized` 10, against the state of
        // the compositor, because the user can maximize the window.
        if (s.zoomed != w.maximized) {
            w.req(w.toplevel, if (s.zoomed) 9 else 10, .{});
            w.flush();
        }
        w.win_state = s;
    }

    /// The states of an `xdg_toplevel.configure`: an array of u32 values,
    /// where 1 is maximized and 2 is full screen.
    const States = struct { maximized: bool = false, fullscreen: bool = false };

    fn toplevelStates(st: []const u8) States {
        var r: States = .{};
        var k: usize = 0;
        while (k + 4 <= st.len) : (k += 4) switch (std.mem.readInt(u32, st[k..][0..4], .little)) {
            1 => r.maximized = true,
            2 => r.fullscreen = true,
            else => {},
        };
        return r;
    }

    /// The maximized state of the last configure of the toplevel.
    fn vWindowZoomed(ptr: *anyopaque, win: *Window) bool {
        const w = self(ptr);
        if (popOf(win) != null) return false;
        return w.maximized;
    }

    /// Reads the events of the compositor while a portal dialog is open,
    /// so the window answers the pings of `xdg_wm_base`.
    fn idleDispatch(ctx: *anyopaque) void {
        const w: *Wayland = @ptrCast(@alignCast(ctx));
        _ = w.readWait(0) catch {};
        w.dispatchMain();
    }

    fn vFileDialog(ptr: *anyopaque, gpa: std.mem.Allocator, opts: *const plat.FileDialog) ?plat.FileDialogResult {
        const w = self(ptr);
        const bus = w.sessionBus() orelse return null;
        w.bus_wait = true;
        defer w.bus_wait = false;
        return portal.fileDialog(gpa, bus, opts, "", .{ .ctx = w, .run = idleDispatch }) catch |e| {
            std.debug.print("ztk: the file chooser portal failed: {s}\n", .{@errorName(e)});
            if (e == error.Disconnected or e == error.BadMessage) {
                bus.deinit();
                w.bus = null;
            }
            return null;
        };
    }

    // ---- Drawing with Vulkan into dma-bufs ----

    /// Prints the cause of the CPU path once to stderr.
    fn cpuNote(comptime fmt: []const u8, args: anytype) void {
        std.debug.print("ztk: the CPU renderer: " ++ fmt ++ "\n", args);
        if (!renderDebug()) std.debug.print("ztk: ZTK_RENDER_DEBUG=1 lists the dma-buf formats of the compositor and the Vulkan devices; add the list to a report\n", .{});
    }

    /// Whether ZTK_RENDER_DEBUG is set: `startGpu` writes the dma-buf list
    /// of the compositor and the Vulkan devices to stderr, and each frame
    /// of the CPU path writes its size, damage, and times.
    fn renderDebug() bool {
        return std.c.getenv("ZTK_RENDER_DEBUG") != null;
    }

    /// Opens Vulkan for the main window when the compositor accepts a
    /// dma-buf of XBGR8888 that the device can make: linear, or another
    /// modifier through VK_EXT_image_drm_format_modifier. The device is
    /// the one of the DRM node of the dma-buf feedback. Else the window
    /// uses the CPU renderer and stderr gets the cause.
    fn startGpu(w: *Wayland) !void {
        if (w.opts.renderer == .cpu) return;
        var want_buf: [64]u64 = undefined;
        const want = w.dmabuf_formats.modifiers(vulkan.drm_format_xbgr8888, &want_buf);
        if (vk_on and renderDebug()) {
            var ew: std.Io.Writer.Allocating = .init(w.gpa);
            defer ew.deinit();
            w.dmabuf_formats.dump(&ew.writer) catch {};
            std.debug.print("{s}", .{ew.written()});
        }
        if (!vk_on) {
            cpuNote("{s}", .{vulkan.reason()});
        } else if (w.dmabuf == 0) {
            cpuNote("the compositor has no zwp_linux_dmabuf_v1 version 3", .{});
        } else if (want.mods.len == 0) {
            cpuNote("the compositor lists no XBGR8888 dma-buf", .{});
        } else if (vulkan.Vulkan.init(w.gpa, .{ .drm_device = if (want.device != 0) want.device else w.dmabuf_formats.device() })) |v| {
            if (renderDebug()) {
                var ebuf: [2048]u8 = undefined;
                var ew: std.Io.Writer = .fixed(&ebuf);
                v.listDevices(&ew) catch {};
                std.debug.print("{s}", .{ew.buffered()});
            }
            const mods = v.exportModifiers(want.mods, &w.gpu_mods);
            w.gpu_mod_count = mods.len;
            if (renderDebug()) {
                std.debug.print("ztk: the XBGR8888 modifiers that {s} can make:", .{v.deviceName()});
                for (mods) |m| std.debug.print(" {x}", .{m});
                std.debug.print("\n", .{});
            }
            if (!v.canExport()) {
                cpuNote("{s} has no dma-buf export", .{v.deviceName()});
            } else if (mods.len == 0) {
                cpuNote("{s} can make none of the {d} XBGR8888 modifiers of the compositor", .{ v.deviceName(), want.mods.len });
            } else if (w.probeGpu(v, mods.len)) |m| {
                if (renderDebug()) std.debug.print("ztk: the GPU renderer: {s}, modifier {x}\n", .{ v.deviceName(), m });
                w.gpu = v;
                return;
            } else |e| {
                if (e == error.NoExport) {
                    cpuNote("{s}", .{vulkan.reason()});
                } else if (e == error.ImportFailed) {
                    cpuNote("the compositor imports no dma-buf of {s} ({d} modifiers tried)", .{ v.deviceName(), mods.len });
                } else cpuNote("Vulkan: {s}", .{@errorName(e)});
            }
            v.deinit();
        } else |e| {
            const r = vulkan.reason();
            if (r.len > 0) cpuNote("Vulkan: {s}: {s}", .{ @errorName(e), r }) else cpuNote("Vulkan: {s}", .{@errorName(e)});
        }
        if (w.opts.renderer == .vulkan) return error.NoGpu;
    }

    /// Finds the modifier of the GPU buffers. It makes a small image with
    /// the first N modifiers of `gpu_mods`, and the compositor tries to
    /// import it (`probeImport`). After a failed import the next try has
    /// the modifiers without the one of the image. A device can list the
    /// extensions and still fail to make the image; the next try then has
    /// linear alone, when the list has it. At the end `gpu_mods` has the
    /// one modifier that worked, for the `create_immed` of each buffer.
    fn probeGpu(w: *Wayland, v: *vulkan.Vulkan, n: usize) !u64 {
        var list = w.gpu_mods[0..n];
        while (list.len > 0) {
            const has_linear = std.mem.indexOfScalar(u64, list, vulkan.drm_mod_linear) != null;
            const t = v.createExported(16, 16, list) catch |e| {
                if (!has_linear or list.len == 1) return e;
                list[0] = vulkan.drm_mod_linear;
                list = list[0..1];
                continue;
            };
            defer v.destroyTarget(t);
            const m = t.modifier;
            if (try w.probeImport(.{ .fd = t.fd, .offset = t.offset, .stride = t.stride, .modifier = m }, 16, 16)) {
                w.gpu_mods[0] = m;
                w.gpu_mod_count = 1;
                return m;
            }
            if (renderDebug()) std.debug.print("ztk: the compositor failed to import modifier {x}\n", .{m});
            const before = list.len;
            list = dropModifier(list, m);
            if (list.len == before) return error.ImportFailed;
        }
        return error.ImportFailed;
    }

    /// LIST without the modifier M, in the same order.
    fn dropModifier(list: []u64, m: u64) []u64 {
        const i = std.mem.indexOfScalar(u64, list, m) orelse return list;
        std.mem.copyForwards(u64, list[i .. list.len - 1], list[i + 1 ..]);
        return list[0 .. list.len - 1];
    }

    /// The one plane of a dma-buf.
    const Plane = struct { fd: i32, offset: u32, stride: u32, modifier: u64 };

    /// Asks the compositor to import the dma-buf of PLANE with the `create`
    /// request of `zwp_linux_buffer_params_v1`. The compositor answers with
    /// the event `created` or `failed`. A failed import of `create_immed`
    /// is a protocol error that ends the connection, but `failed` is not.
    /// Returns whether the compositor made the buffer. The buffer is
    /// destroyed at once.
    fn probeImport(w: *Wayland, t: Plane, width: u32, height: u32) !bool {
        const dup = linux.dup(t.fd);
        if (@as(isize, @bitCast(dup)) < 0) return error.DupFailed;
        const params = try w.new(I.dmabuf_params, .main, 0);
        w.conn.setCreates(params, 0, I.buffer);
        w.req(w.dmabuf, 1, .{params});
        const mod = t.modifier;
        w.req(params, 1, .{ wire.Fd{ .fd = @intCast(dup) }, @as(u32, 0), t.offset, t.stride, @as(u32, @truncate(mod >> 32)), @as(u32, @truncate(mod)) });
        w.probe = .pending;
        w.probe_buffer = 0;
        w.req(params, 2, .{ @as(i32, @intCast(width)), @as(i32, @intCast(height)), vulkan.drm_format_xbgr8888, @as(u32, 0) });
        // The answer can come after the sync of a roundtrip.
        var n: u32 = 0;
        while (w.probe == .pending and n < 10) : (n += 1) try w.roundtrip();
        const got = w.probe;
        w.probe = .idle;
        w.destroy(params, 0);
        if (got != .created) return false;
        w.req(w.probe_buffer, 0, .{});
        w.conn.forget(w.probe_buffer);
        w.probe_buffer = 0;
        return true;
    }

    /// Stops the GPU path after a failed draw. The next frames use the CPU renderer.
    fn stopGpu(w: *Wayland, e: anyerror) void {
        if (!vk_on) return;
        const v = w.gpu orelse return;
        cpuNote("a Vulkan draw failed: {s}", .{@errorName(e)});
        for (&w.gbufs) |*b| if (b.*) |gb| {
            w.freeGpuBuf(v, gb);
            b.* = null;
        };
        v.deinit();
        w.gpu = null;
        // The CPU path draws the whole next frame.
        w.back.drop(w.gpa);
    }

    fn freeGpuBuf(w: *Wayland, v: *vulkan.Vulkan, b: *GpuBuf) void {
        w.destroy(b.buffer, 0);
        v.destroyTarget(b.target);
        w.gpa.destroy(b);
    }

    /// An exported image and a `wl_buffer` of it from `zwp_linux_buffer_params_v1`.
    /// ZTK_DMABUF_FAIL=1 makes each dma-buf fail as a refused import
    /// does, so a test can check the move to the CPU renderer
    /// (tests/stacks, docs/dev/linux-stacks.md).
    fn makeGpuBuf(w: *Wayland, v: *vulkan.Vulkan, width: u32, height: u32) !*GpuBuf {
        if (std.c.getenv("ZTK_DMABUF_FAIL") != null) return error.DmabufImportFailed;
        const t = try v.createExported(width, height, w.gpu_mods[0..w.gpu_mod_count]);
        errdefer v.destroyTarget(t);
        const b = try w.gpa.create(GpuBuf);
        errdefer w.gpa.destroy(b);
        // The send closes its descriptor after the flush, and the target keeps its own.
        const dup = linux.dup(t.fd);
        if (@as(isize, @bitCast(dup)) < 0) return error.DupFailed;
        const params = try w.new(I.dmabuf_params, .main, 0);
        w.req(w.dmabuf, 1, .{params});
        const mod = t.modifier;
        w.req(params, 1, .{ wire.Fd{ .fd = @intCast(dup) }, @as(u32, 0), t.offset, t.stride, @as(u32, @truncate(mod >> 32)), @as(u32, @truncate(mod)) });
        const buffer = try w.new(I.buffer, .main, 0);
        w.req(params, 3, .{ buffer, @as(i32, @intCast(width)), @as(i32, @intCast(height)), vulkan.drm_format_xbgr8888, @as(u32, 0) });
        w.destroy(params, 0);
        b.* = .{ .target = t, .buffer = buffer, .width = width, .height = height };
        return b;
    }

    /// A buffer of the ring that the compositor released, of the size of the frame.
    fn gpuBufferFor(w: *Wayland, v: *vulkan.Vulkan, width: u32, height: u32) !*GpuBuf {
        var spins: u32 = 0;
        while (true) : (spins += 1) {
            for (&w.gbufs) |*slot| if (slot.*) |b| {
                if (@atomicLoad(bool, &b.busy, .acquire)) continue;
                if (b.width == width and b.height == height) return b;
                w.freeGpuBuf(v, b);
                slot.* = null;
            };
            for (&w.gbufs) |*slot| if (slot.* == null) {
                slot.* = try w.makeGpuBuf(v, width, height);
                return slot.*.?;
            };
            // Each buffer is busy: wait for a release.
            if (spins == 100) return error.NoFreeBuffer;
            try w.roundtrip();
        }
    }

    /// Draws one frame with Vulkan into a dma-buf and commits it. A scene
    /// that equals the last one commits no buffer.
    fn drawGpu(w: *Wayland, v: *vulkan.Vulkan, win: *Window, scene: *const Scene) !void {
        const h = renderer.frameHash(scene, &w.atlas);
        if (h == w.scene_hash and w.ack_serial == 0) return;
        const b = try w.gpuBufferFor(v, scene.width, scene.height);
        v.setTarget(b.target);
        try v.draw(scene, &w.atlas);
        w.scene_hash = h;
        @atomicStore(bool, &b.busy, true, .release);
        w.commit(win, b.buffer, scene.width, scene.height, &.{});
    }

    // ---- Popups ----

    fn popOf(win: *const Window) ?*Pop {
        return @ptrCast(@alignCast(win.impl orelse return null));
    }

    const PopField = enum { xdg_surface, popup, frame_cb };

    fn popById(w: *Wayland, id: u32, field: PopField) ?*Pop {
        w.lock.lock();
        defer w.lock.unlock();
        for (w.pops.items) |p| {
            const v = switch (field) {
                .xdg_surface => p.xdg_surface,
                .popup => p.popup,
                .frame_cb => p.frame_cb,
            };
            if (v == id) return p;
        }
        return null;
    }

    /// How far to move a popup, so that its box is in the window. weston
    /// does not flip or slide a popup, whatever the positioner asks for. A
    /// client does not know its place on the screen, but a window that fills
    /// the screen has the same edges, so ztk does it there. `box` is the
    /// place that `side` gives, and `flipped` the one at the other side of
    /// the anchor, both in the window.
    fn keepInside(side: plat.Popup.Side, box: geom.Rect, flipped: geom.Point, area: geom.Size) geom.Point {
        var at: geom.Point = .{ .x = box.x, .y = box.y };
        switch (side) {
            .right, .left => if ((box.x < 0 or box.x + box.w > area.w) and flipped.x >= 0 and flipped.x + box.w <= area.w) {
                at.x = flipped.x;
            },
            .below, .above => if ((box.y < 0 or box.y + box.h > area.h) and flipped.y >= 0 and flipped.y + box.h <= area.h) {
                at.y = flipped.y;
            },
        }
        at.x = @max(@min(at.x, area.w - box.w), 0);
        at.y = @max(@min(at.y, area.h - box.h), 0);
        return .{ .x = at.x - box.x, .y = at.y - box.y };
    }

    /// `keepInside` for a popup of the box `bw` by `bh`, or no move when
    /// its toplevel does not fill the screen.
    fn insideMove(w: *Wayland, opt: plat.Popup, bw: i32, bh: i32) geom.Point {
        var area: geom.Size = if (w.window) |x| x.size else return .{};
        var big = w.maximized or w.fullscreen_now;
        // The place of the parent surface in its toplevel.
        var o: geom.Point = .{};
        var up = popOf(opt.parent);
        while (up) |p| : (up = p.parent) {
            if (p.top) {
                area = p.win.size;
                big = p.csd.states.maximized or p.csd.states.fullscreen;
                break;
            }
            o.x += p.win.pos.x;
            o.y += p.win.pos.y;
        }
        if (!big) return .{};
        const a: geom.Rect = .{ .x = o.x + opt.anchor.x, .y = o.y + opt.anchor.y, .w = @max(opt.anchor.w, 1), .h = @max(opt.anchor.h, 1) };
        const right = a.x + a.w + opt.offset.x;
        const left = a.x - bw + opt.offset.x;
        const below = a.y + a.h + opt.offset.y;
        const above = a.y - bh + opt.offset.y;
        const x, const y, const fx, const fy = switch (opt.side) {
            .right => .{ right, a.y + opt.offset.y, left - 2 * opt.offset.x, 0 },
            .left => .{ left, a.y + opt.offset.y, right - 2 * opt.offset.x, 0 },
            .below => .{ a.x + opt.offset.x, below, 0, above - 2 * opt.offset.y },
            .above => .{ a.x + opt.offset.x, above, 0, below - 2 * opt.offset.y },
        };
        return keepInside(opt.side, .{ .x = x, .y = y, .w = bw, .h = bh }, .{ .x = fx, .y = fy }, area);
    }

    fn createPopup(w: *Wayland, size: geom.Size, opt: plat.Popup) !*Window {
        var parent_xdg = w.xdg_surface;
        if (parent_xdg == 0) return error.NoParent;
        var pm: geom.Insets = .{};
        if (popOf(opt.parent)) |pp| {
            parent_xdg = pp.xdg_surface;
            pm = pp.margin;
        } else if (opt.parent != w.window) return error.NoParent;
        const m = opt.margin;
        const bw = @max(size.w - m.left - m.right, 1);
        const bh = @max(size.h - m.top - m.bottom, 1);
        const win = try w.gpa.create(Window);
        errdefer w.gpa.destroy(win);
        win.* = .{ .size = size, .scale = @as(f32, @floatFromInt(w.scale120)) / 120.0 };
        const p = try w.gpa.create(Pop);
        errdefer w.gpa.destroy(p);
        const pos = try w.new(I.positioner, .main, 0);
        w.req(w.wm_base, 1, .{pos});
        w.req(pos, 1, .{ bw, bh });
        const a = opt.anchor;
        w.req(pos, 2, .{ a.x - pm.left, a.y - pm.top, @max(a.w, 1), @max(a.h, 1) });
        // Anchors and gravities: top_left 5, bottom_left 6, top_right 7, bottom_right 8.
        // Adjustments: slide_x 1, slide_y 2, flip_x 4, flip_y 8.
        const anchor: u32, const gravity: u32, const adjust: u32 = switch (opt.side) {
            .below => .{ 6, 8, 8 | 1 | 2 },
            .above => .{ 5, 7, 8 | 1 | 2 },
            .right => .{ 7, 8, 4 | 1 | 2 },
            .left => .{ 5, 6, 4 | 1 | 2 },
        };
        w.req(pos, 3, .{anchor});
        w.req(pos, 4, .{gravity});
        w.req(pos, 5, .{adjust});
        const move = w.insideMove(opt, bw, bh);
        const off: geom.Point = .{ .x = opt.offset.x + move.x, .y = opt.offset.y + move.y };
        w.req(pos, 6, .{ off.x, off.y });
        const surface = try w.new(I.surface, .main, 0);
        w.req(w.compositor, 0, .{surface});
        const xs = try w.new(I.xdg_surface, .main, 0);
        w.req(w.wm_base, 2, .{ xs, surface });
        const xp = try w.new(I.popup, .main, 0);
        w.req(xs, 2, .{ xp, parent_xdg, pos });
        w.destroy(pos, 0);
        p.* = .{ .owner = w, .win = win, .surface = surface, .xdg_surface = xs, .popup = xp, .margin = m, .parent_margin = pm, .parent = popOf(opt.parent), .atlas = Atlas.init(w.gpa) };
        // The place before the configure: the box below or right of the anchor.
        win.pos = switch (opt.side) {
            .below, .left => .{ .x = a.x + off.x - m.left, .y = a.y + a.h + off.y - m.top },
            .right, .above => .{ .x = a.x + a.w + off.x - m.left, .y = a.y + off.y - m.top },
        };
        win.impl = p;
        w.req(xs, 3, .{ m.left, m.top, bw, bh });
        const serial = @atomicLoad(u32, &w.press_serial, .acquire);
        if (opt.grab and serial != 0 and w.seat != 0 and (p.parent == null or p.parent.?.grabbed)) {
            w.req(xp, 1, .{ w.seat, serial });
            p.grabbed = true;
        }
        if (w.viewporter != 0) {
            p.viewport = try w.new(I.viewport, .main, 0);
            w.req(w.viewporter, 1, .{ p.viewport, surface });
        }
        w.lock.lock();
        w.pops.append(w.gpa, p) catch {
            w.lock.unlock();
            w.freePopup(p);
            return error.OutOfMemory;
        };
        w.lock.unlock();
        w.req(surface, 6, .{});
        var spins: u32 = 0;
        while (!p.configured and spins < 50) : (spins += 1) try w.roundtrip();
        return win;
    }

    /// True when a popup surface exists.
    fn menuPosted(w: *Wayland) bool {
        w.lock.lock();
        defer w.lock.unlock();
        for (w.pops.items) |p| if (!p.top) return true;
        return false;
    }

    /// The window of a toplevel surface: the main window or another
    /// toplevel. A popup surface gives null.
    fn topOfSurface(w: *Wayland, surf: u32) ?*Window {
        if (surf == w.surface) return w.window;
        w.lock.lock();
        defer w.lock.unlock();
        for (w.pops.items) |p| if (p.surface == surf) return if (p.top) p.win else null;
        return null;
    }

    /// A toplevel other than the main window: its own `xdg_toplevel` with
    /// the app id of the main window, drawn by the CPU renderer as a popup
    /// is. It waits for the first configure, as `createPopup` does.
    fn createTop(w: *Wayland, opts: plat.WindowOptions) !*Window {
        const win = try w.gpa.create(Window);
        errdefer w.gpa.destroy(win);
        win.* = .{ .size = opts.size, .scale = @as(f32, @floatFromInt(w.scale120)) / 120.0 };
        const p = try w.gpa.create(Pop);
        errdefer w.gpa.destroy(p);
        const surface = try w.new(I.surface, .main, 0);
        w.req(w.compositor, 0, .{surface});
        const xs = try w.new(I.xdg_surface, .main, 0);
        w.req(w.wm_base, 2, .{ xs, surface });
        const xt = try w.new(I.subtop, .main, 0);
        w.req(xs, 1, .{xt});
        w.req(xt, 3, .{wire.Str{ .s = w.opts.app_id }});
        p.* = .{ .owner = w, .win = win, .surface = surface, .xdg_surface = xs, .popup = xt, .top = true, .margin = .{}, .parent_margin = .{}, .atlas = Atlas.init(w.gpa) };
        win.impl = p;
        w.req(xt, 2, .{wire.Str{ .s = if (opts.title.len > 0) opts.title else "ztk" }});
        p.title.set(if (opts.title.len > 0) opts.title else "ztk");
        p.csd.deco = try w.askDecorations(xt);
        if (w.viewporter != 0) {
            p.viewport = try w.new(I.viewport, .main, 0);
            w.req(w.viewporter, 1, .{ p.viewport, surface });
        }
        w.lock.lock();
        w.pops.append(w.gpa, p) catch {
            w.lock.unlock();
            w.freePopup(p);
            return error.OutOfMemory;
        };
        w.lock.unlock();
        w.req(surface, 6, .{});
        var spins: u32 = 0;
        while (!p.configured and spins < 50) : (spins += 1) try w.roundtrip();
        return win;
    }

    fn freePopup(w: *Wayland, p: *Pop) void {
        if (p.frame_cb != 0) w.conn.destroyed(p.frame_cb);
        w.destroy(p.viewport, 0);
        w.destroy(p.csd.deco, 0);
        w.destroy(p.popup, 0);
        w.destroy(p.xdg_surface, 0);
        w.destroy(p.surface, 0);
        for (p.bufs) |b| if (b) |buf| freeBuf(w, buf);
        p.atlas.deinit();
        const win = p.win;
        w.gpa.destroy(p);
        w.gpa.destroy(win);
        w.flush();
    }

    /// Drops the events of a window that goes. The end of a finger stays,
    /// as a cancel in the main window: its gesture is still open.
    fn dropEvents(w: *Wayland, list: *std.ArrayListUnmanaged(Event), win: *Window) void {
        var i: usize = 0;
        while (i < list.items.len) {
            const ev = &list.items[i];
            if (ev.window() != win) {
                i += 1;
            } else if (ev.* == .touch and (ev.touch.phase == .ended or ev.touch.phase == .cancelled) and w.window != null) {
                ev.touch.window = w.window.?;
                ev.touch.phase = .cancelled;
                i += 1;
            } else _ = list.orderedRemove(i);
        }
    }

    fn destroyPopup(w: *Wayland, p: *Pop) void {
        if (p.top) if (w.a11y) |b| b.closed(p.win);
        w.lock.lock();
        for (w.pops.items, 0..) |x, i| if (x == p) {
            _ = w.pops.orderedRemove(i);
            break;
        };
        if (w.ptr_win == p.win) w.ptr_win = null;
        if (w.key_win == p.win) w.key_win = null;
        // The queued events of the popup go away with it.
        w.dropEvents(&w.touch_frame, p.win);
        w.dropEvents(&w.events, p.win);
        // A finger on the popup gives no more events here. Its gesture ends
        // in the main window, or the next finger would do nothing.
        for (&w.fingers) |*f| if (f.id != null and f.win == p.win) {
            f.win = w.window;
            w.queueFinger(f, .cancelled, timeMs());
            if (w.lead == f.id) w.lead = null;
            f.* = .{};
            w.flushFrame();
        };
        w.lock.unlock();
        w.freePopup(p);
    }

    /// A buffer of a popup that the compositor released. The render thread
    /// draws a popup, and the UI thread reads the release events. So the
    /// draw waits up to 100 ms for a release, and does no roundtrip.
    fn popBuffer(w: *Wayland, p: *Pop, width: u32, height: u32) !*Buf {
        var tries: u32 = 0;
        while (tries < 100) : (tries += 1) {
            for (&p.bufs) |*slot| {
                if (slot.*) |b| {
                    if (@atomicLoad(bool, &b.busy, .acquire)) continue;
                    if (b.width == width and b.height == height) return b;
                    freeBuf(w, b);
                    slot.* = null;
                }
                slot.* = try w.makeBuf(width, height, shm_argb8888);
                return slot.*.?;
            }
            host.sleepUs(1000);
        }
        return error.NoFreeBuffer;
    }

    /// Draws one frame of a popup into a shared memory buffer with premultiplied alpha.
    fn drawPopup(ctx: *anyopaque, frame: *const Frame) anyerror!void {
        const p: *Pop = @ptrCast(@alignCast(ctx));
        const w = p.owner;
        for (frame.patches.items) |pa| try p.atlas.applyPatch(pa);
        if (!p.configured) return;
        const scene = &frame.scene;
        const need = @as(usize, scene.width) * scene.height * 4;
        const img = try w.gpa.alloc(u8, need);
        defer w.gpa.free(img);
        var cur: Image = .{ .width = scene.width, .height = scene.height, .pixels = img };
        cpu.render(scene, &p.atlas, &cur);
        const buf = try w.popBuffer(p, cur.width, cur.height);
        // RGBA to ARGB8888 (bytes B, G, R, A).
        var i: usize = 0;
        while (i < need) : (i += 4) {
            buf.data[i] = img[i + 2];
            buf.data[i + 1] = img[i + 1];
            buf.data[i + 2] = img[i];
            buf.data[i + 3] = img[i + 3];
        }
        if (p.viewport != 0) {
            w.req(p.viewport, 2, .{ p.win.size.w, p.win.size.h });
        } else if (w.compositor_version >= 3) {
            w.req(p.surface, 8, .{@as(i32, @intCast(w.int_scale))});
        }
        if (p.top) w.setGeometry(&p.csd, p.xdg_surface, p.win.size);
        w.req(p.surface, 1, .{ buf.buffer, @as(i32, 0), @as(i32, 0) });
        @atomicStore(bool, &p.csd.shown, true, .release);
        w.req(p.surface, 9, .{ @as(i32, 0), @as(i32, 0), @as(i32, @intCast(cur.width)), @as(i32, @intCast(cur.height)) });
        @atomicStore(bool, &buf.busy, true, .release);
        w.req(p.surface, 6, .{});
        w.flush();
    }
};

test {
    _ = wire;
    _ = xkb;
    _ = decor;
    _ = dmabuf_mod;
}

test "wayland: a popup at an edge flips to the other side, or slides into the window" {
    const t = std.testing;
    const area: geom.Size = .{ .w = 720, .h = 1280 };
    const move = Wayland.keepInside;
    // With room, nothing moves.
    try t.expectEqual(geom.Point{}, move(.right, .{ .x = 500, .y = 100, .w = 200, .h = 90 }, .{ .x = 90, .y = 0 }, area));
    // A submenu goes to the left of its menu, and one with no room there slides.
    try t.expectEqual(geom.Point{ .x = -410 }, move(.right, .{ .x = 600, .y = 100, .w = 200, .h = 90 }, .{ .x = 190, .y = 0 }, area));
    try t.expectEqual(geom.Point{ .x = -80 }, move(.right, .{ .x = 600, .y = 100, .w = 200, .h = 90 }, .{ .x = -20, .y = 0 }, area));
    // A menu goes above its point, and slides at the side.
    try t.expectEqual(geom.Point{ .x = -80, .y = -91 }, move(.below, .{ .x = 600, .y = 1201, .w = 200, .h = 90 }, .{ .x = 0, .y = 1110 }, area));
    // A menu that is larger than the window shows its start.
    try t.expectEqual(geom.Point{ .x = -5, .y = -5 }, move(.below, .{ .x = 5, .y = 5, .w = 900, .h = 1300 }, .{ .x = 0, .y = -1300 }, area));
}

test "wayland: a uri-list gives the paths of its file URIs" {
    const t = std.testing;
    const got = try portal.uriListPaths(t.allocator, "# a comment\r\nfile:///tmp/a%20b.txt\r\nhttps://x.org/y\r\nfile:///srv/c\r\n");
    defer t.allocator.free(got);
    try t.expectEqualStrings("/tmp/a b.txt\x00/srv/c", got);
}

test "wayland: the states of a toplevel configure" {
    const t = std.testing;
    const max = Wayland.toplevelStates(&[_]u8{ 4, 0, 0, 0, 1, 0, 0, 0 });
    try t.expect(max.maximized and !max.fullscreen);
    const full = Wayland.toplevelStates(&[_]u8{ 2, 0, 0, 0, 4, 0, 0 });
    try t.expect(!full.maximized and full.fullscreen);
    try t.expect(!Wayland.toplevelStates(&.{}).maximized);
}

test "wayland: the scale of a new window is the scale of all the outputs (ztk#2303)" {
    const t = std.testing;
    const one: Output = .{ .id = 1, .scale = 2 };
    var two = one;
    two.id = 2;
    try t.expectEqual(@as(?u32, 2), Wayland.commonScale(&.{ one, two }));
    two.scale = 1;
    try t.expectEqual(@as(?u32, null), Wayland.commonScale(&.{ one, two }));
    try t.expectEqual(@as(?u32, null), Wayland.commonScale(&.{}));
}

test "wayland: the logical size of an output" {
    const o: Output = .{ .id = 1, .mode = .{ .w = 1920, .h = 1200 } };
    try std.testing.expectEqual(geom.Size{ .w = 1920, .h = 1200 }, o.logical(120).?);
    // A scale of 1.5 and a scale of 2.
    try std.testing.expectEqual(geom.Size{ .w = 1280, .h = 800 }, o.logical(180).?);
    var t2 = o;
    t2.scale = 2;
    try std.testing.expectEqual(geom.Size{ .w = 960, .h = 600 }, t2.logical(0).?);
    // The transform 1 turns the output by 90 degrees.
    t2.transform = 1;
    try std.testing.expectEqual(geom.Size{ .w = 600, .h = 960 }, t2.logical(0).?);
    // No mode yet.
    try std.testing.expect((Output{ .id = 2 }).logical(120) == null);
}

test "wayland: a delete of text-input-v3 counts bytes, and the core gets characters" {
    const t = std.testing;
    // "aé|ü€b": the cursor is after "aé" (3 bytes).
    const text = "a\u{e9}\u{fc}\u{20ac}b";
    const d = Wayland.deleteChars(text, 3, 2, 5);
    try t.expectEqual(@as(u32, 1), d.before); // é
    try t.expectEqual(@as(u32, 2), d.after); // ü€
    // A count past the copy stops at its ends.
    const e = Wayland.deleteChars(text, 3, 100, 100);
    try t.expectEqual(@as(u32, 2), e.before);
    try t.expectEqual(@as(u32, 3), e.after);
    // A count that ends inside a character takes that character.
    const f = Wayland.deleteChars(text, 3, 1, 1);
    try t.expectEqual(@as(u32, 1), f.before);
    try t.expectEqual(@as(u32, 1), f.after);
}

test "wayland: dropModifier keeps the order of the others" {
    var l = [_]u64{ 5, 7, 0, 9 };
    try std.testing.expectEqualSlices(u64, &.{ 5, 0, 9 }, Wayland.dropModifier(&l, 7));
    var l2 = [_]u64{ 5, 0 };
    try std.testing.expectEqualSlices(u64, &.{ 5, 0 }, Wayland.dropModifier(&l2, 3));
}

/// A fake compositor for `probeImport` on one end of a socket pair. It
/// answers `wl_display.sync`, and the `create` of
/// `zwp_linux_buffer_params_v1` with `failed` for the modifier REJECT and
/// with `created` for each other one. It stops at the end of the stream.
fn fakeImporter(fd: i32, reject: u64) void {
    var buf: [4096]u8 = undefined;
    var len: usize = 0;
    var mod: u64 = 0;
    while (true) {
        const r = linux.read(fd, buf[len..].ptr, buf.len - len);
        if (@as(isize, @bitCast(r)) <= 0) return;
        len += r;
        var pos: usize = 0;
        while (len - pos >= 8) {
            const id = std.mem.readInt(u32, buf[pos..][0..4], .little);
            const word = std.mem.readInt(u32, buf[pos + 4 ..][0..4], .little);
            const size: usize = word >> 16;
            const op = word & 0xffff;
            if (len - pos < size) break;
            const body = buf[pos + 8 .. pos + size];
            pos += size;
            const arg = struct {
                fn at(b: []const u8, i: usize) u32 {
                    return std.mem.readInt(u32, b[4 * i ..][0..4], .little);
                }
            }.at;
            if (id == 1 and op == 0) {
                // sync: done on the callback, then delete_id.
                fakeSend(fd, arg(body, 0), 0, &.{0});
                fakeSend(fd, 1, 1, &.{arg(body, 0)});
            } else if (op == 1 and body.len == 20) {
                // add: the fd comes as ancillary data, which the read drops.
                mod = (@as(u64, arg(body, 3)) << 32) | arg(body, 4);
            } else if (op == 2 and body.len == 16) {
                if (mod == reject) fakeSend(fd, id, 1, &.{}) else fakeSend(fd, id, 0, &.{0xff000001});
            }
        }
        std.mem.copyForwards(u8, buf[0 .. len - pos], buf[pos..len]);
        len -= pos;
    }
}

fn fakeSend(fd: i32, id: u32, op: u16, args: []const u32) void {
    var msg: [32]u8 = undefined;
    const size: u32 = @intCast(8 + 4 * args.len);
    std.mem.writeInt(u32, msg[0..4], id, .little);
    std.mem.writeInt(u32, msg[4..8], (size << 16) | op, .little);
    for (args, 0..) |a, i| std.mem.writeInt(u32, msg[8 + 4 * i ..][0..4], a, .little);
    _ = linux.write(fd, &msg, size);
}

test "wayland: a failed import of the probe is no protocol error, and a created one gives a buffer" {
    const gpa = std.testing.allocator;
    var fds: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) != 0) return error.SkipZigTest;
    const reject: u64 = 0x300000000606011;
    const th = try std.Thread.spawn(.{}, fakeImporter, .{ fds[1], reject });
    defer {
        th.join();
        _ = linux.close(fds[1]);
    }
    const conn = try wire.Conn.fromFd(gpa, fds[0]);
    const w = try gpa.create(Wayland);
    w.* = .{ .gpa = gpa, .conn = conn, .opts = .{}, .atlas = Atlas.init(gpa), .dmabuf_formats = .init(gpa) };
    defer {
        w.atlas.deinit();
        w.dmabuf_formats.deinit();
        conn.deinit();
        gpa.destroy(w);
    }
    w.dmabuf = try w.new(I.dmabuf, .main, 0);
    var pipe: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.pipe2(&pipe, .{ .CLOEXEC = true }))) != 0) return error.SkipZigTest;
    defer for (pipe) |f| {
        _ = linux.close(f);
    };
    const plane: Wayland.Plane = .{ .fd = pipe[0], .offset = 0, .stride = 64, .modifier = reject };
    try std.testing.expect(!try w.probeImport(plane, 16, 16));
    try std.testing.expect(!conn.failed);
    var ok = plane;
    ok.modifier = 0x300000000606014;
    try std.testing.expect(try w.probeImport(ok, 16, 16));
    try std.testing.expect(!conn.failed);
    try std.testing.expectEqual(@as(u32, 0), w.probe_buffer);
}

test "wayland: another thread ends the wait on a machine with no pointer" {
    const gpa = std.testing.allocator;
    var fds: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) != 0) return error.SkipZigTest;
    defer _ = linux.close(fds[1]);
    const conn = try wire.Conn.fromFd(gpa, fds[0]);
    const w = try Wayland.make(gpa, conn, .{});
    defer {
        for (w.wake_ui) |fd| _ = linux.close(fd);
        w.atlas.deinit();
        w.dmabuf_formats.deinit();
        conn.deinit();
        gpa.destroy(w);
    }
    // No seat came, so there is no input thread.
    try std.testing.expect(w.input_thread == null);
    const th = try std.Thread.spawn(.{}, Wayland.vWake, .{@as(*anyopaque, w)});
    defer th.join();
    const start = Wayland.nowUs();
    try std.testing.expect(!try w.readWait(5000));
    try std.testing.expect(Wayland.nowUs() - start < 4_000_000);
}

test "wayland: the events of a pinch give its steps and its scale (ztk#2422)" {
    const t = std.testing;
    var scale: f32 = 3;
    var none: [0]i32 = .{};
    var a: wire.Args = .{ .data = &.{}, .fds = &none };
    try t.expectEqual(@as(?event.TouchPhase, .began), Wayland.pinchStep(0, &a, &scale));
    try t.expectEqual(@as(f32, 1), scale);
    // update: time, dx, dy, scale 1.5, rotation, in 24.8 fixed point.
    var up: [20]u8 = undefined;
    for ([_]i32{ 7, 0, 0, 384, 0 }, 0..) |v, i| std.mem.writeInt(i32, up[i * 4 ..][0..4], v, .little);
    a = .{ .data = &up, .fds = &none };
    try t.expectEqual(@as(?event.TouchPhase, .moved), Wayland.pinchStep(1, &a, &scale));
    try t.expectEqual(@as(f32, 1.5), scale);
    // end: serial, time, cancelled.
    var end: [12]u8 = undefined;
    for ([_]i32{ 1, 8, 1 }, 0..) |v, i| std.mem.writeInt(i32, end[i * 4 ..][0..4], v, .little);
    a = .{ .data = &end, .fds = &none };
    try t.expectEqual(@as(?event.TouchPhase, .cancelled), Wayland.pinchStep(2, &a, &scale));
    try t.expectEqual(@as(f32, 1.5), scale);
    end[8] = 0;
    a = .{ .data = &end, .fds = &none };
    try t.expectEqual(@as(?event.TouchPhase, .ended), Wayland.pinchStep(2, &a, &scale));
}

test "wayland: the MIME type of a drag for the target under the pointer" {
    const files: plat.DropTypes = .{ .files = true };
    const text: plat.DropTypes = .{ .text = true };
    try std.testing.expectEqualStrings("text/uri-list", Wayland.dragMime(true, 2, files).?);
    try std.testing.expectEqualStrings("text/plain", Wayland.dragMime(true, 2, text).?);
    try std.testing.expectEqualStrings("text/uri-list", Wayland.dragMime(true, null, text).?);
    try std.testing.expect(Wayland.dragMime(false, 2, files) == null);
    try std.testing.expect(Wayland.dragMime(true, 2, .{}) == null);
}

test "wayland: a drag is accepted only over a drop target, and the drop has its point" {
    const t = std.testing;
    const gpa = t.allocator;
    var fds: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) != 0) return error.SkipZigTest;
    defer _ = linux.close(fds[1]);
    const conn = try wire.Conn.fromFd(gpa, fds[0]);
    const w = try gpa.create(Wayland);
    w.* = .{ .gpa = gpa, .conn = conn, .opts = .{}, .atlas = Atlas.init(gpa), .dmabuf_formats = .init(gpa) };
    defer {
        w.atlas.deinit();
        w.dmabuf_formats.deinit();
        w.events.deinit(gpa);
        w.offers.deinit(gpa);
        gpa.free(w.drop_data);
        gpa.free(w.drop_prev);
        conn.deinit();
        gpa.destroy(w);
    }
    var win: Window = .{ .size = .{ .w = 200, .h = 100 }, .scale = 1 };
    w.window = &win;
    w.surface = 5;
    w.data_version = 3;
    // The target of text is the left half of the window.
    w.drop_test = .{ .ctx = w, .call = struct {
        fn f(_: *anyopaque, _: *Window, x: f32, _: f32, _: plat.DropTypes) plat.DropTypes {
            return if (x < 100) .{ .text = true } else .{};
        }
    }.f };
    const run = struct {
        fn f(x: *Wayland, op: u16, words: []const u32) void {
            const none: [0]i32 = .{};
            var a: wire.Args = .{ .data = std.mem.sliceAsBytes(words), .fds = &none };
            x.onDataDevice(op, &a);
        }
        /// The actions of each set_actions request since the last call:
        /// one digit for each request.
        fn actions(fd: i32, buf: *[1024]u8) []const u8 {
            var in: [1024]u8 = undefined;
            const n = linux.recvfrom(fd, &in, in.len, linux.MSG.DONTWAIT, null, null);
            var len: usize = 0;
            if (@as(isize, @bitCast(n)) <= 0) return "";
            var at: usize = 0;
            while (at + 8 <= n) {
                const word = std.mem.readInt(u32, in[at + 4 ..][0..4], .little);
                if (word & 0xffff == 4) {
                    buf[len] = '0' + in[at + 8];
                    len += 1;
                }
                at += word >> 16;
            }
            return buf[0..len];
        }
    };
    const id: u32 = 0xff000001;
    var buf: [1024]u8 = undefined;
    try w.offers.append(gpa, .{ .id = id, .text_type = 0, .uris = true });
    // enter: serial, surface, x 150, y 20, offer. Then motion: time, x, y.
    run.f(w, 1, &.{ 9, 5, 150 << 8, 20 << 8, id });
    try t.expectEqualStrings("0", run.actions(fds[1], &buf));
    try t.expectEqual(@as(usize, 0), w.events.items.len);
    run.f(w, 3, &.{ 1, 40 << 8, 20 << 8 });
    run.f(w, 3, &.{ 2, 41 << 8, 20 << 8 });
    // One answer for the two points of the same target.
    try t.expectEqualStrings("1", run.actions(fds[1], &buf));
    run.f(w, 3, &.{ 3, 150 << 8, 20 << 8 });
    try t.expectEqualStrings("0", run.actions(fds[1], &buf));
    run.f(w, 3, &.{ 4, 30 << 8, 25 << 8 });
    // A drag of this app: the data comes with no pipe.
    w.out_source = 9;
    w.out_text = "hello";
    // A drag of this app can move (2), else copy (1).
    w.acceptDrag();
    try t.expectEqualStrings("13", run.actions(fds[1], &buf));
    run.f(w, 4, &.{});
    w.out_source = 0;
    const want = [_]event.DropPhase{ .enter, .over, .leave, .enter, .drop };
    try t.expectEqual(want.len, w.events.items.len);
    for (want, w.events.items) |p, e| try t.expectEqual(p, e.drop.phase);
    const d = w.events.items[4].drop;
    try t.expectEqualStrings("hello", d.text);
    try t.expectEqual(@as(f32, 30), d.x);
    try t.expectEqual(@as(f32, 25), d.y);
    // A second drop in the same batch fails, and the data of the first
    // one stays.
    try w.offers.append(gpa, .{ .id = id, .text_type = 0, .uris = false });
    run.f(w, 1, &.{ 10, 5, 40 << 8, 20 << 8, id });
    run.f(w, 4, &.{});
    try t.expectEqual(@as(usize, 7), w.events.items.len);
    try t.expectEqual(event.DropPhase.leave, w.events.items[6].drop.phase);
    try t.expectEqualStrings("hello", w.events.items[4].drop.text);
    // A new drag with no leave before it ends the old one.
    w.events.clearRetainingCapacity();
    w.drag_inside = true;
    run.f(w, 1, &.{ 11, 5, 40 << 8, 20 << 8, 0 });
    try t.expectEqual(event.DropPhase.leave, w.events.items[0].drop.phase);
}

/// A Wayland on one end of a socket pair, for a test that is the compositor.
const Pair = struct {
    w: *Wayland,
    server: i32,

    fn init(gpa: std.mem.Allocator) !Pair {
        var fds: [2]i32 = undefined;
        if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) != 0) return error.SkipZigTest;
        const w = try gpa.create(Wayland);
        w.* = .{ .gpa = gpa, .conn = try wire.Conn.fromFd(gpa, fds[0]), .opts = .{}, .atlas = Atlas.init(gpa), .dmabuf_formats = .init(gpa) };
        return .{ .w = w, .server = fds[1] };
    }

    fn deinit(p: Pair) void {
        const w = p.w;
        const gpa = w.gpa;
        w.events.deinit(gpa);
        gpa.free(w.source_text);
        w.atlas.deinit();
        w.dmabuf_formats.deinit();
        w.conn.deinit();
        gpa.destroy(w);
        _ = linux.close(p.server);
    }

    /// The serial of the last `set_selection` that came, or null.
    fn selection(p: Pair) ?u32 {
        var buf: [4096]u8 = undefined;
        const rc = linux.recvfrom(p.server, &buf, buf.len, linux.MSG.DONTWAIT, null, null);
        if (@as(isize, @bitCast(rc)) <= 0) return null;
        var pos: usize = 0;
        var got: ?u32 = null;
        while (pos + 8 <= rc) {
            const size = std.mem.readInt(u32, buf[pos + 4 ..][0..4], .little);
            if (std.mem.readInt(u32, buf[pos..][0..4], .little) == p.w.data_device and size & 0xffff == 1)
                got = std.mem.readInt(u32, buf[pos + 12 ..][0..4], .little);
            pos += size >> 16;
        }
        return got;
    }
};

test "wayland: a text of the clipboard before the first input goes out with the serial of the focus (ztk#2511)" {
    const t = std.testing;
    const p = try Pair.init(t.allocator);
    defer p.deinit();
    const w = p.w;
    w.data_mgr = try w.new(I.data_mgr, .main, 0);
    w.data_device = try w.new(I.data_device, .main, 0);
    Wayland.vClipboardSet(w, "STRING", "one");
    try t.expectEqual(@as(?u32, 0), p.selection());
    var none: [0]i32 = .{};
    var enter: [12]u8 = @splat(0);
    std.mem.writeInt(u32, enter[0..4], 42, .little);
    var a: wire.Args = .{ .data = &enter, .fds = &none };
    w.onKeyboard(1, &a);
    try t.expectEqual(@as(?u32, 42), p.selection());
    // The next focus does not take the clipboard again.
    std.mem.writeInt(u32, enter[0..4], 50, .little);
    a = .{ .data = &enter, .fds = &none };
    w.onKeyboard(1, &a);
    try t.expectEqual(@as(?u32, null), p.selection());
    Wayland.vClipboardSet(w, "STRING", "two");
    try t.expectEqual(@as(?u32, 50), p.selection());
}

/// Answers one `wl_display.sync` after 5.5 s.
fn slowServer(fd: i32) void {
    var buf: [64]u8 = undefined;
    if (@as(isize, @bitCast(linux.read(fd, &buf, buf.len))) < 12) return;
    var none = [_]linux.pollfd{.{ .fd = -1, .events = 0, .revents = 0 }};
    _ = linux.poll(&none, 1, 5500);
    const cb = std.mem.readInt(u32, buf[8..12], .little);
    fakeSend(fd, cb, 0, &.{0});
    fakeSend(fd, 1, 1, &.{cb});
}

test "wayland: a compositor that answers after more than 5 s keeps its client, and a lost one ends the wait (ztk#2511)" {
    const t = std.testing;
    const p = try Pair.init(t.allocator);
    defer p.deinit();
    const th = try std.Thread.spawn(.{}, slowServer, .{p.server});
    defer th.join();
    try p.w.roundtrip();
    _ = linux.shutdown(p.server, linux.SHUT.RDWR);
    try t.expect(std.meta.isError(p.w.roundtrip()));
}

test "wayland: the first size inside the bounds" {
    const t = std.testing;
    try t.expectEqual(geom.Size{ .w = 800, .h = 600 }, Wayland.clampBounds(.{ .w = 1000, .h = 600 }, .{ .w = 800, .h = 700 }));
    try t.expectEqual(geom.Size{ .w = 1000, .h = 600 }, Wayland.clampBounds(.{ .w = 1000, .h = 600 }, .{}));
}
