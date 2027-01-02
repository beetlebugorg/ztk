//! One ztk instance on one interpreter. The App owns the widget tree and
//! the table of widget paths. `init` adds the commands of ztk to the
//! interpreter and makes the root widget ".". The field `user` of the
//! interpreter holds the App, so a native command can find it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const themes = @import("themes/themes.zig");
const TkLook = @import("ttk/style.zig").Tk;
const num = @import("base/num.zig");
const childapp = @import("childapp.zig");
const compact = @import("compact.zig");
const flex_mod = @import("flex.zig");
const scriptpaths = @import("scriptpaths.zig");
const ztcl = @import("ztcl");
const widget = @import("widget.zig");
const style_mod = @import("style.zig");
const cmds = @import("cmds.zig");
const loop = @import("loop.zig");
const layout = @import("layout.zig");
const grid = @import("grid.zig");
const geom = @import("base/geom.zig");
const paint = @import("paint.zig");
const scene_mod = @import("scene.zig");
const titlebar = @import("titlebar.zig");
const wm_mod = @import("wm.zig");
const render_thread = @import("render/thread.zig");
const anim = @import("anim.zig");
const record_mod = @import("record.zig");
const animate_mod = @import("animate.zig");
const stats_mod = @import("stats.zig");
const bind = @import("bind.zig");
const dispatch = @import("dispatch.zig");
const focus_mod = @import("focus.zig");
const font_mod = @import("text/font.zig");
const atlas_mod = @import("text/atlas.zig");
const event = @import("base/event.zig");
const platform_mod = @import("platform/platform.zig");
const guest_mod = @import("guest.zig");
const Platform = platform_mod.Platform;
const Hub = @import("hub.zig").Hub;
const Widget = widget.Widget;
const Class = widget.Class;

pub const Options = struct {
    /// The hub of the apps of the process, for an app after the first
    /// (hub.zig). Null: the app makes the hub and owns it.
    hub: ?*Hub = null,
    /// The class of ".". Tk uses the program name with a capital letter.
    root_class: []const u8 = "Ztk",
    /// With no embedded fonts (the web build): gives the bytes of the
    /// built-in faces (`font.Fonts.Loader`).
    font_loader: ?font_mod.Fonts.Loader = null,
    /// Loads a part of the web build at its first use (`parts.zig`).
    part_loader: ?@import("parts.zig").Loader = null,
    /// The last fallback of the built-in faces, for a character that no
    /// face has: the fonts of the browser in the web build
    /// (`platform/webtext.zig`).
    font_last_resort: ?@import("text/system.zig").System = null,
    /// The result of `winfo name .`.
    app_name: []const u8 = "ztk",
    /// The first look: Ember, else the modern look with the sheet of the
    /// platform. The tests of the modern colors turn it off.
    ember: bool = true,
    platform: Platform,
    /// Where the trace of a background error goes. Null means stderr.
    err_output: ?ztcl.Output = null,
    /// True for the dark scheme.
    dark: bool = false,
    /// A browser on macOS or iOS (`App.host_mac`).
    host_mac: bool = false,
    /// The folder that `ztk::style load` reads. Null: the command is not allowed.
    style_root: ?[]const u8 = null,
    /// For `ztk::style load`.
    io: ?std.Io = null,
    /// False: each transition has the duration 0. `ZTK_NO_ANIMATION=1` sets it in the program.
    animations: bool = true,
    /// The paint of the widgets through pictures, on unless
    /// `ZTK_RECORD=0`; `ZTK_RECORD_CHECK=1` checks each replay
    /// (docs/dev/widget-recording.md).
    record: record_mod.Mode = .on,
    /// The time of the process start on the system clock, for the time to the first frame.
    start_us: i64 = 0,
    /// The arena size of the interpreter that triggers a compact.
    compact_threshold: usize = 8 << 20,
    /// How the frames are drawn. A backend that cannot draw on another thread always uses `inline_draw`.
    render_mode: render_thread.Mode = .inline_draw,
    /// True: `ztk::hotkey` can register global shortcuts. The ztk program
    /// sets it with `--allow hotkey`.
    hotkeys: bool = false,
    /// True: `ztk::webview` can show the web view of the system. The ztk
    /// program sets it with `--allow webview`.
    webview: bool = false,
    chromium: bool = false,
    /// The container of a guest: the `.` of the app shows in it and gets
    /// no window of the system (`guest.zig`).
    guest_in: ?*widget.Widget = null,
    /// What the command `exit` calls. Null: the command gives an error.
    on_exit: ?*const fn (code: u8) noreturn = null,
};

/// The largest side of a window in logical pixels. A larger request gets this size.
pub const max_window: i32 = 8192;

/// The largest side of a frame in device pixels.
const max_frame: u32 = 16384;

pub const PartMove = union(enum) {
    none,
    one: struct { anim: scene_mod.FrameAnim, now: f32 },
    /// Parts move with other timings.
    mixed,
    /// `paintOwn` paints the stops: the parts note nothing.
    blocked,
};

/// The window, the renderer, and the window manager state of a toplevel
/// other than ".". The `data` of the toplevel widget holds it.
pub const Top = struct {
    win: *platform_mod.Window,
    render: *render_thread.RenderThread,
    wm: wm_mod.State = .{},
    frame_requested: bool = false,
    /// The atlas takes that the surface of the window has (`Atlas.takePatchesFor`).
    atlas_seen: u32 = atlas_mod.Atlas.seen_none,
};

/// The calls of the core into `ztk::game` (`game/game.zig`).
pub const GameHooks = struct {
    /// A frame of a toplevel at the time of the backend, before its draw.
    frame: *const fn (app: *App, top: *Widget, time_us: i64) void,
    /// A toplevel got or lost the focus.
    focus: *const fn (app: *App, top: *Widget, focused: bool) void,
    /// A step of the life of the app, such as `background`.
    lifecycle: *const fn (app: *App, state: event.Lifecycle) void,
    /// An event that `bind.deliver` gives to a widget, before its bindings.
    see: *const fn (app: *App, ev: *const bind.WidgetEvent) void,
    deinit: *const fn (app: *App) void,
};

/// The windowing system of `wm.windowingOf`: one of the three of Tk, or
/// another name that the script set (`other`: read the variable).
pub const Windowing = enum { x11, win32, aqua, other };

pub const App = struct {
    gpa: std.mem.Allocator,
    it: *ztcl.Interp,
    root: ?*Widget = null,
    /// The size of the screen of `winfo screenwidth`, from the flag `--size`
    /// of the ztk program. Null: 1920 by 1080, or the root window if larger.
    screen_size: ?geom.Size = null,
    /// The data folder of the user for the app on a desktop, which the
    /// ztk program finds (`tk appdata`). Empty: none. The game saves keep
    /// to `game_data`.
    desktop_data: []const u8 = "",
    /// The documents folder of the user on a desktop (`tk documents`).
    /// Empty: none.
    desktop_documents: []const u8 = "",
    /// The folder of the saves of `game save` on a desktop, which the ztk
    /// program finds (ztk#946). Empty with `game_data_missing` set: the
    /// program found none, and a save gives that cause as its error.
    /// Both empty: an embedder that gave no folder.
    game_data: []const u8 = "",
    game_data_missing: []const u8 = "",
    widgets: std.StringHashMapUnmanaged(*Widget) = .empty,
    /// The serial of the next widget (`Widget.serial`).
    widget_serial: u64 = 0,
    classes: std.StringHashMapUnmanaged(*const Class) = .empty,
    /// Each command handle. `deinit` frees them.
    handles: ?*widget.Handle = null,
    /// The handles that no command has. The next widgets take them.
    spare_handles: ?*widget.Handle = null,
    /// True when a handle lost its widget and `leave` has keys to remove.
    keys_pending: bool = false,
    /// The cache of option lookups (`options.findFor`).
    opt_cache: [@import("options.zig").opt_cache_len]@import("options.zig").OptSlot = @splat(.{}),
    /// The function of the command `trace` at the start. A compact needs it.
    trace_native: ?ztcl.interp.NativeFn = null,
    /// Widgets in the state `dead`. `leave` frees them.
    dead: struct { head: ?*Widget = null, len: usize = 0 } = .{},
    root_class: []const u8,
    app_name: []const u8,
    /// The count of open `enter` calls. The dead list is freed at 0.
    callback_depth: u32 = 0,
    /// Logical pixels for each point. `tk scaling` sets it.
    scaling: f64 = 96.0 / 72.0,
    platform: Platform,
    /// The window of ".". Null after "." is deleted.
    window: ?*platform_mod.Window = null,
    /// The window of an app that shows in a frame of another app.
    guest: ?guest_mod.Window = null,
    /// The guests of this app under the pointer and the fingers.
    guests: guest_mod.Input = .{},
    loop: loop.Loop,
    err_output: ?ztcl.Output,
    /// The background errors that wait for the idle time. The first one
    /// stays here while its handler runs (ztk#2514).
    bg_queue: std.ArrayList(Waiting) = .empty,
    styles: style_mod.StyleSet,
    /// The themes and the settings of `ttk::style`.
    ttk: @import("ttk/style.zig").Data = .{},
    /// The ids of the theme sheet and the platform sheet (0: none), and the look.
    theme_sheet: u32 = 0,
    platform_sheet: u32 = 0,
    /// The sheet of the web cursors (`themes/web-cursors.css`), or 0.
    web_cursor_sheet: u32 = 0,
    /// The sheet of `--system-accent` (0: none).
    accent_sheet: u32 = 0,
    /// The sheet of the colors of a contrast theme (0: none), and the colors.
    contrast_sheet: u32 = 0,
    contrast_colors: ?platform_mod.Appearance.ContrastColors = null,
    /// The colors of the system of Windows at the last appearance event,
    /// by index of GetSysColor (ztk#2521). A change parses again the
    /// options that name one of them.
    system_colors: [25]?geom.Color = @splat(null),
    classic_look: bool = false,
    /// The answer of `wm.windowingOf`, kept until ::ztk::priv::windowingsystem
    /// changes (`ws_flag`): the canvas asks it for each box. null: not
    /// known yet.
    windowing: ?Windowing = null,
    ws_flag: @import("ztcl").trace.Flag = .{},
    /// The theme of Tk of the look, or null for the modern look.
    tk_look: ?TkLook = null,
    /// The theme over the modern sheet (an index of `themes.list`), such
    /// as Ember, in place of the sheet of the platform. Null for the
    /// modern and classic looks.
    skin: ?u8 = null,
    skin_sheet: u32 = 0,
    env: style_mod.Env = .{},
    /// The state of `ztk::debug`.
    dbg: @import("debug.zig").State = .{},
    style_root: ?[]const u8 = null,
    io: ?std.Io = null,
    on_exit: ?*const fn (code: u8) noreturn = null,
    hotkeys_allowed: bool = false,
    webview_allowed: bool = false,
    /// The grant of the embedder for the Chromium engine of `ztk::webview`
    /// (`ztk --allow chromium`, ztk#1871): a downloaded native engine has
    /// the full power of the app, as `exec` has.
    chromium_allowed: bool = false,
    /// Set by `post` from any thread: `pass` then calls `inbox_drain`.
    inbox_pending: std.atomic.Value(bool) = .init(false),
    /// The hook that takes the work that other threads posted, such as
    /// the messages of `ztk::webview` (`webview/hub.zig`). True when it
    /// ran a script.
    inbox_drain: ?*const fn (app: *App) bool = null,
    /// The count of answers that other threads still owe the app, such
    /// as a pending `eval` of a web view. A run with no live backend
    /// waits while it is above 0.
    inbox_owed: u32 = 0,
    /// The count of objects of other threads that can post at any time,
    /// such as a web view with a page. `vwait` waits while it is above 0,
    /// and a run with no live backend still ends with no other work.
    inbox_sources: u32 = 0,
    /// The generation of the style set at the last restyle.
    style_gen: u32 = 0,
    /// The queue of backend events, in order. The events before
    /// `event_head` are delivered. A nested `update` continues at the
    /// head, so each event is delivered one time and in order.
    events: std.ArrayListUnmanaged(event.Event) = .empty,
    event_head: usize = 0,
    fonts: font_mod.Fonts,
    /// The page of glyphs and images: `own_atlas`, or the one of the host
    /// of a guest.
    atlas: *atlas_mod.Atlas,
    own_atlas: atlas_mod.Atlas,
    /// The pixels of the layer images of `transform` (layers.zig).
    layer_cache: @import("layers.zig").Cache = .{},
    /// The render thread, or the inline draw. It owns the renderer and the present step.
    render: *render_thread.RenderThread = undefined,
    /// True after `render` is valid, until `deinit` frees it.
    render_ready: bool = false,
    wm: wm_mod.State = .{},
    /// The state of `wm` for each menu, by the address of its widget. A
    /// menu is a toplevel of Tk with no window of ztk, so it has no `Top`
    /// (winMenu-14.2 on Windows: the title and the master of a torn-off
    /// menu went to ".").
    menu_wm: std.AutoHashMapUnmanaged(usize, *wm_mod.State) = .empty,
    /// The count of the scripts that ran before for the event of the
    /// binding that runs now: `%M`.
    bind_matched: u32 = 0,
    /// The atoms of `winfo atom` (base/atoms.zig).
    atoms: @import("base/atoms.zig").Table = .{},
    bindings: bind.Table,
    /// The last events, for the sequences of `bind`.
    history: bind.History = .{},
    focus: focus_mod.Focus = .{},
    dispatch: dispatch.State = .{},
    /// Counts up when a compact of the interpreter makes compiled scripts invalid.
    script_gen: u32 = 0,
    /// The top-level command that `runScript` runs now.
    script_top: ?*const ztcl.interp.Script = null,
    /// True while the App is deleted: no Destroy binding runs.
    closing: bool = false,
    /// The state of the dialog that asks for a capability (capask.zig),
    /// in a run with a window.
    capask: ?*@import("capask.zig").State = null,
    /// The count of `ztk::toast`, for the path of its label (toast.zig).
    toasts: u32 = 0,
    /// The slides of `ztk::toast` that wait for a timer, freed at the end
    /// of the app (toast.zig).
    toast_slides: ?*anyopaque = null,
    /// Above 0 while `event generate` or `ztk::inject` gives an event:
    /// a sealed widget drops it (capask.zig).
    synthetic: u32 = 0,
    /// Above 0 while the App handles an input event of the backend (or of
    /// `ztk::inject`): a key, the pointer, the wheel, or a finger. A view
    /// glides only for such an event; a script, `event generate`, and a
    /// timer move it at once, as in Tk (scroll.zig).
    input: u32 = 0,
    /// The clock of the last input event of the user, for `tk inactive`;
    /// 0 until the first event or the first ask.
    input_at_us: i64 = 0,
    /// The calls of `event generate` with `-when head`, `mark`, or `tail`,
    /// without the `-when` words, owned: the next pass runs them in this
    /// order. `gen_mark` is the last one of `-when mark`.
    gen_queue: std.ArrayListUnmanaged([][]u8) = .empty,
    gen_mark: ?usize = null,
    /// The FocusOut and FocusIn events of a change of the focus by a
    /// command (`focus.set`): the next pass gives them, as the X server
    /// gives them to Tk after the command returns. The paths are owned.
    focus_queue: std.ArrayListUnmanaged(focus_mod.Queued) = .empty,
    /// The embedded windows that `testembed` lists (testcmds.zig).
    embed_records: std.ArrayListUnmanaged(@import("testcmds.zig").Record) = .empty,
    /// The count of frames that were drawn.
    frames: u64 = 0,
    /// `run` returns after this count of frames.
    max_frames: ?u64 = null,
    /// True for a capture run (`--exit-after-frames`, `--screenshot`): an
    /// idle window draws a frame again after `idle_frame_us` on the clock
    /// of the loop, so the count of frames grows also when only a timer
    /// that draws nothing runs (ztk#2258).
    capture: bool = false,
    /// The clock of the loop at the last frame.
    last_frame_us: i64 = 0,
    /// True in `update geometry`: `frame` does the geometry and the paint, and
    /// leaves the picture to the next frame of the loop.
    no_picture: bool = false,
    /// The clock of the loop at the last frame that a change drew: a frame
    /// of `capture` does not move it.
    last_change_us: i64 = 0,
    /// True while the next frame comes from `capture` only.
    capture_frame: bool = false,
    /// Set from a signal handler (SIGTERM, SIGINT) of the `ztk` program:
    /// the loop ends as at the close of the last window.
    stop_signal: std.atomic.Value(bool) = .init(false),
    /// A step of a wait for a backend that cannot block in a wait (the web
    /// build): it runs one frame of events and draws, and then gives the
    /// control to the host until its next frame. It returns false when the
    /// host cannot take the control now, and the wait goes on as with no
    /// step. `vwait` and `tkwait` call it through `doOneEvent`.
    wait_step: ?*const fn (app: *App) ztcl.Error!bool = null,
    /// The worker of the main thread of ztcl that has the message hook of
    /// `threadWake`. The worker exists after the first command of
    /// `thread`, so `doOneEvent` sets the hook when it changes.
    hook_worker: ?*anyopaque = null,
    /// The thread that ends the wait when a channel with a handler is
    /// ready (chanwake.zig), made at the first wait that needs it.
    chan_wake: ?*@import("chanwake.zig").ChanWake = null,
    /// Writes the output of `puts` that waits in a buffer, at the start of
    /// each pass, so that a pipe or a file gets it while the app runs.
    flush_output: ?*const fn () void = null,
    /// Called at the end of each frame with the time, when set: the
    /// section of `ztk --observe` (`observe.zig`).
    frame_hook: ?*const fn (app: *App, now_us: i64) void = null,
    /// Called at the end of each frame, when set: the places of the web
    /// views of an engine with a window of its own (`webview/widget.zig`).
    webview_frame: ?*const fn (app: *App) void = null,
    /// The splash of `--direct` (`splash.zig`): the art, then the splash
    /// made at the first frame, and the time of that frame.
    splash_art: @import("splash.zig").Art = .none,
    splash: ?@import("splash.zig").Splash = null,
    splash_t0: i64 = 0,
    /// The jingle of the splash waits for the end of its first frame.
    splash_sound: bool = false,
    /// The wall clock for the statistics, in microseconds.
    wall: *const fn () i64 = wallNow,
    animations: bool = true,
    anims: std.ArrayListUnmanaged(anim.Anim) = .empty,
    /// Render threads with no window, for the next toplevels. A threaded
    /// App starts one at its start, so the first toplevel opens with no
    /// thread start, and a toplevel that closes gives its thread back.
    render_pool: std.ArrayListUnmanaged(*render_thread.RenderThread) = .empty,
    /// A frame of the live resize of the system runs: it draws on the UI
    /// thread (`liveResize`).
    live_resizing: bool = false,
    key_anims: std.ArrayListUnmanaged(anim.KeyAnim) = .empty,
    /// The animations of `ztk::animate`.
    opt_anims: @import("animate.zig").State = .{},
    /// True: each animation shows its end state at once: the setting of
    /// the system for less motion, or `ztk::animate reduce`.
    reduce_motion: bool = false,
    /// True in a browser on macOS or iOS (`ztk_host_mac` of web.zig): the
    /// shortcuts take Command for Primary and the names of the Mac, as
    /// a native app there does.
    host_mac: bool = false,
    /// Loads a part of the web build at its first use (`parts.zig`).
    part_loader: ?@import("parts.zig").Loader = null,
    /// The light that follows the focus (`lamplight.zig`).
    lamp: @import("lamplight.zig").State = .{},
    /// True after `ztk::animate reduce` with a value: the script chose, and
    /// the setting of the system no longer applies.
    reduce_motion_set: bool = false,
    /// The script chose the scheme with `ztk::style scheme light|dark`,
    /// so a change of the system leaves it.
    scheme_set: bool = false,
    /// The settings of accessibility that the backend reads (`ztk::has`).
    system_reads: platform_mod.Appearance.Reads = .{},
    /// The backend reads the setting of less motion.
    system_reads_motion: bool = false,
    /// While set, `anim.shown` gives this style for this widget. The paint uses it
    /// to paint the start of a transition for the render thread.
    /// True when a paint asks for the next frame: a part of a widget moves.
    anim_more: bool = false,
    /// The time of the frame that set `anim_more`.
    anim_more_us: i64 = -1,
    /// A paint moved or mapped a widget (the embedded windows of a text):
    /// the frame reports its Map and Configure events after the paint.
    paint_moved: bool = false,
    /// The frame that the paint fills, for the transitions of the render thread.
    anim_frame: ?*scene_mod.Frame = null,
    paint_override: ?struct { widget: *const Widget, style: *const style_mod.Style } = null,
    /// The moves of parts in the paint of one widget, for `paintOwn`.
    part_move: PartMove = .none,
    /// The paint of the widgets through their pictures (`paintRecorded`).
    record: record_mod.Mode = .on,
    /// The mesh of a replay of a `mesh` command.
    record_scratch: @import("draw/draw.zig").Mesh = .{},
    /// The replays of pictures, and the replays that the check found
    /// different from a paint (`ZTK_RECORD_CHECK=1`).
    record_replays: u64 = 0,
    record_mismatches: u32 = 0,
    /// True while `paintOwn` paints the parts at the end of their moves.
    part_end: bool = false,
    /// The drag of a scrollbar thumb, for the view that it scrolls.
    scroll_link: ?@import("scroll.zig").Link = null,
    /// The fractions of a pixel of the trackpad scrolls that no
    /// `<TouchpadScroll>` gave yet, across and down (#830).
    touch_rest: [2]f32 = .{ 0, 0 },
    /// The axis of the gesture of a trackpad that scrolls now: 0 none
    /// yet, 1 across, 2 down (`dispatch.lockAxis`), and the time of its
    /// last step.
    touch_axis: u2 = 0,
    touch_last_ms: u32 = 0,
    /// True while the bindings of a `<TouchpadScroll>` of the system run:
    /// a view with an elastic edge stretches under its pixels (#1074).
    in_touchpad: bool = false,
    /// The step while the bindings of a `<MouseWheel>` of the system run, so
    /// a binding with no use for it gives it to a flex container
    /// (`ttk/notebook.zig`). Null in an event of `event generate`.
    wheel_step: ?@import("flex.zig").Step = null,
    /// True while a scroll of the system runs its bindings and only the
    /// class TNotebook binds it, so its binding can scroll a flex container.
    /// Another binding does its own scroll.
    wheel_alone: bool = false,
    /// The wheel events of the two axes over a notebook since the pointer
    /// went in (`ttk/notebook.zig`).
    notebook_wheel: [2]u32 = .{ 0, 0 },
    /// True while the fingers are on the trackpad, from the phases of the
    /// system (`event.ScrollPhase`), and the time of the last event of the
    /// gesture: the elastic edge keeps its band until the fingers lift, as
    /// in AppKit (`scroll.View.shown`).
    touch_held: bool = false,
    touch_held_us: i64 = 0,
    /// The contents of the clipboard (`clipboard append`).
    clipboard: @import("clipboard.zig").Store = .{},
    /// True for an app from a URL (wasmapp.zig): the clipboard of the
    /// system is not read and not written.
    sandboxed: bool = false,
    named_fonts: @import("fontcmd.zig").Store = .{},
    option_db: @import("optiondb.zig").Store = .{},
    /// The sequences of the virtual events of `event add`.
    virtual_events: std.ArrayListUnmanaged(bind.VirtualDef) = .empty,
    /// The input method: what the backend has, and the composition text.
    text_input: @import("textinput.zig").State = .{},
    /// The on-screen keyboard (`osk/keyboard.zig`).
    osk: @import("osk/keyboard.zig").State = .{},
    /// The magnifier of the text cursor (lens.zig).
    lens: @import("lens.zig").State = .{},
    /// The font scale of the system (`Appearance.font_scale`).
    font_scale: f64 = 1,
    /// The icons of `ztk::tray`.
    trays: @import("tray.zig").State = .{},
    /// Runs an event of a native view: set by `native/command.zig` when
    /// the backend has native views, so the core imports no command file.
    on_native: ?*const fn (app: *App, handle: u32, kind: event.NativeEvent) void = null,
    /// The open share sheet of `ztk::share::sheet` (ztk#903).
    share: @import("share.zig").State = .{},
    /// The hooks of `ztk::game`: set by `game/game.zig` at the first call
    /// of the command, so the core imports no command file.
    game: ?*const GameHooks = null,
    /// The state of `ztk::game`, owned by `game/game.zig`.
    game_ctx: ?*anyopaque = null,
    /// The namespace of the native views, `ios` or `android`: set by
    /// `native/command.zig`. Empty with no native views.
    native_ns: []const u8 = "",
    /// The progress and the badge of `ztk::taskbar`.
    taskbar: @import("platform/platform.zig").Taskbar = .{},
    /// The display that this app shares with other apps, or null
    /// (platform.Shared). main.zig sets it.
    shared_display: ?platform_mod.Shared = null,
    /// The hub of the apps of the process (hub.zig), and whether this app made it.
    hub: *Hub = undefined,
    hub_owned: bool = false,
    /// The texts spoken by the screen readers: the last of `ztk::announce`
    /// and of the live regions (`a11y.zig`).
    a11y_log: @import("a11y.zig").Log = .{},
    /// True while `exit` destroys the windows before the process ends.
    exiting: bool = false,
    /// Called by `exit` before it destroys the windows: the `ztk` program
    /// writes the picture of `--screenshot` while the windows exist.
    before_exit: ?*const fn () void = null,
    /// The shortcuts of `ztk::hotkey`.
    hotkeys: @import("hotkey.zig").State = .{},
    /// The table of `ztk::shortcut`.
    shortcuts: @import("shortcut.zig").State = .{},
    /// The documents of `ztk::document`.
    documents: @import("document.zig").State = .{},
    /// The tables of `tk attribtable` (Tk 9.1).
    attribs: @import("attribtable.zig").State = .{},
    /// Runs at the end of the delete of each widget, after its <Destroy>
    /// bindings (`jscall.zig`).
    widget_gone: ?*const fn (app: *App, w: *Widget) void = null,
    /// The controller of the documents (`ztk::documents`).
    doc_controller: @import("documents.zig").Controller = .{},
    /// The drop targets of `tkdnd::drop_target`.
    dnd: @import("dnd.zig").State = .{},
    /// The accent color of the system, when the backend gives one. The themes do not use it yet.
    accent: ?geom.Color = null,
    anim_last_us: i64 = -1,
    /// The end of the last move of a widget to its new place (`layout.startSlide`).
    slide_until_us: i64 = 0,
    /// True from a resize of a window by the user to the end of the next
    /// frame: the layout moves the widgets at once.
    no_slide: bool = false,
    /// The frame count of the window that paints now (`Widget.painted`).
    paint_frame: u32 = 0,
    /// True when the last paint drew a widget on the way to its place.
    slides_painted: bool = false,
    anim_requested_us: i64 = -1,
    stats: stats_mod.Stats = .{},
    /// `dialogs.tcl` is loaded (dialogs.zig).
    dialogs_loaded: bool = false,
    start_us: i64 = 0,
    compact_threshold: usize = 8 << 20,
    /// The arena size after the last compact, or at the start.
    compact_base: usize = 0,
    /// Counts the arrange calls of the layout pass, for the tests.
    arrange_count: u64 = 0,
    /// Counts the containers that `containerCheck` looked at, for the tests.
    container_checks: u64 = 0,
    /// The count of widgets that the paint visited, for the tests.
    paint_count: u64 = 0,
    /// True when a widget has the style flag. `restyle` clears it.
    style_pending: bool = true,
    /// True from a request for a frame until the frame event arrives.
    frame_requested: bool = false,
    /// True after a change that can make or break a segmented row
    /// (`segments.zig`). The next frame checks the rows.
    segments_pending: bool = false,
    /// The grab of `grab`, and the tooltips of `ztk::tooltip` by widget path (owned).
    grab: @import("grab.zig").State = .{},
    tip: @import("grab.zig").Tip = .{},
    /// The open list of a `ttk::combobox`.
    popdown: @import("ttk/combobox.zig").Popdown = .{},
    /// The first menu of the posted chain of drawn menus.
    menu_root: ?*Widget = null,
    /// The point of the press that posted the chain, while that button is
    /// down and the pointer stays near it: its release picks no entry. Also
    /// the point where a cascade opened under the pointer.
    menu_guard: ?[2]i32 = null,
    /// The start of the finger that opened the cascade of `menu_guard`. The
    /// press of a tap comes when that finger lifts, however long it stays.
    menu_guard_finger: ?u32 = null,
    /// The toplevel that shows the posted chain.
    menu_top: ?*Widget = null,
    /// The menus of the last closed chain during their close move.
    menu_fade: @import("widgets/menudraw.zig").Fade = .{},
    /// The menu button that posted the chain, or null.
    menu_button: ?*Widget = null,
    /// The popup windows of the posted chain, for a backend with `Platform.popups`.
    menu_pops: @import("widgets/menupop.zig").Pops = .{},
    /// The popup windows of the list of a combobox and of a tooltip, for a backend with `Platform.popovers`.
    popovers: @import("popover.zig").Pops = .{},
    /// The atlas takes that the surface of the window of "." has.
    atlas_seen: u32 = 0,
    /// The menu widget of each native menu id. The ids come from the hub.
    menu_ids: std.AutoHashMapUnmanaged(u32, *Widget) = .empty,
    tooltips: std.StringHashMapUnmanaged([]u8) = .empty,
    /// The browser build: the text of a file of the page by its name, or null.
    virtual_file: ?*const fn (name: []const u8) ?[]const u8 = null,
    /// The toplevels other than ".", oldest first.
    tops: std.ArrayListUnmanaged(*Widget) = .empty,
    /// True in `update idletasks`: the Map events of a toplevel that maps
    /// wait for the event loop (`reportGeometry`).
    hold_maps: bool = false,
    /// A Map event waits for the event loop.
    maps_held: bool = false,
    /// The images of `image create photo`.
    images: @import("image.zig").Registry = .{},
    /// The pictures of `ztk::draw`, by name (src/drawcmd.zig).
    pictures: std.StringArrayHashMapUnmanaged(*@import("draw/draw.zig").Picture) = .empty,
    /// The bitmaps of the `@file` names of canvas items.
    file_bitmaps: @import("canvas/bitmaps.zig").Store = .{},

    pub fn init(gpa: std.mem.Allocator, it: *ztcl.Interp, opts: Options) !*App {
        const app = try create(gpa, it, opts);
        // From here `deinit` owns each part, so no other cleanup runs.
        // The first app of the thread decides whether the names of the
        // system colors are valid. The app of a child interpreter with Tk
        // follows it, and its end leaves the setting as it was.
        const names = &@import("base/tkcolors.zig").system_names;
        if (names.* == null) names.* = .{ .ctx = app, .on = systemNamesOn, .read = systemColorRead };
        app.start(opts) catch |e| {
            app.deinit();
            return e;
        };
        return app;
    }

    fn systemNamesOn(ctx: *anyopaque) bool {
        const app: *App = @ptrCast(@alignCast(ctx));
        return std.mem.eql(u8, @import("wm.zig").windowingOf(app), "win32");
    }

    /// A color of the system of Windows as the platform gives it now
    /// (ztk#2521).
    fn systemColorRead(ctx: *anyopaque, index: u8) ?[3]u8 {
        const app: *App = @ptrCast(@alignCast(ctx));
        const c = app.platform.systemColor(index) orelse return null;
        return .{ c.r, c.g, c.b };
    }

    /// Runs the native `trace` command. The name is not used, so a script that
    /// renames or replaces `trace` does not change the traces of ztk.
    pub fn callTrace(app: *App, words: []const ztcl.Value) ztcl.Error!ztcl.Value {
        const f = app.trace_native orelse return app.it.fail("the trace command is not available", .{});
        return f(app.it, words, null);
    }

    /// Makes the App value. On an error each part that it made is freed.
    fn create(gpa: std.mem.Allocator, it: *ztcl.Interp, opts: Options) !*App {
        const app = try gpa.create(App);
        errdefer gpa.destroy(app);
        var fonts = try font_mod.Fonts.initWith(gpa, opts.font_loader);
        fonts.system = opts.platform.textSystem();
        fonts.last_resort = opts.font_last_resort;
        errdefer fonts.deinit();
        const rc = try gpa.dupe(u8, opts.root_class);
        errdefer gpa.free(rc);
        const an = try gpa.dupe(u8, opts.app_name);
        errdefer gpa.free(an);
        // The first app makes the hub of the process and owns it; another
        // app of the process joins the hub of `opts.hub`.
        const hub = opts.hub orelse try Hub.create(gpa);
        errdefer if (opts.hub == null) hub.destroy();
        try hub.add(app);
        errdefer hub.remove(app);
        // The last step that can fail, so this copy needs no cleanup.
        const root_dir: ?[]const u8 = if (opts.style_root) |r| try gpa.dupe(u8, r) else null;
        app.* = .{ .gpa = gpa, .it = it, .root_class = rc, .app_name = an, .platform = opts.platform, .loop = undefined, .err_output = opts.err_output, .styles = style_mod.StyleSet.init(gpa), .io = opts.io, .on_exit = opts.on_exit, .hotkeys_allowed = opts.hotkeys, .webview_allowed = opts.webview, .chromium_allowed = opts.chromium, .animations = opts.animations, .record = opts.record, .start_us = opts.start_us, .compact_threshold = opts.compact_threshold, .fonts = fonts, .atlas = undefined, .own_atlas = atlas_mod.Atlas.init(gpa), .bindings = bind.Table.init(gpa), .hub = hub, .hub_owned = opts.hub == null };
        app.atlas = &app.own_atlas;
        if (opts.guest_in) |c| {
            app.guest = guest_mod.window(app, c);
            app.atlas = c.app.atlas;
            // The host paints the menus and the lists of the guest too.
            app.platform.native_menus = false;
            app.platform.native_lists = false;
            app.platform.popups = false;
        }
        app.env.dark = opts.dark;
        app.host_mac = opts.host_mac;
        app.part_loader = opts.part_loader;
        app.env.coarse = opts.platform.touch;
        // On a touch screen only a key of a keyboard shows the focus.
        if (opts.hub == null and opts.platform.touch) hub.focus_shown = false;
        // With no --dark, the scheme follows the system when the backend gives it.
        if (!opts.dark) app.followSystem();
        app.followSystemColors();
        app.followMotion();
        app.followFontRender();
        app.style_root = root_dir;
        app.loop = loop.Loop.init(app, app.platform.clock());
        // The callbacks of the backend go through the hub to the app of the window.
        if (app.hub_owned) {
            app.platform.setLiveResize(.{ .ctx = app.hub, .call = Hub.liveResize, .tick = Hub.liveTick });
            app.platform.setAccessTree(.{ .ctx = app.hub, .call = Hub.accessTree, .root = Hub.accessRoot, .act = Hub.accessAct, .value = Hub.accessValue, .edit = Hub.accessEdit, .span = Hub.accessSpan, .set_value = Hub.accessSetValue });
            app.platform.setDropTest(.{ .ctx = app.hub, .call = Hub.dropTest });
            app.platform.setMenuHandler(.{ .ctx = app.hub, .call = Hub.menuCall });
        }
        return app;
    }

    /// A window at a new size during the live resize of the system: the
    /// resize, then one frame at once, inside the loop of the system.
    pub fn liveResize(ctx: *anyopaque, w: *platform_mod.Window, size: geom.Size) void {
        const app: *App = @ptrCast(@alignCast(ctx));
        app.handleEvent(.{ .resize = .{ .window = w, .size = size } });
        const top = app.topOfWindow(w) orelse return;
        // The frame draws on this thread and shows before the system shows
        // the new size (`RenderThread.submitHere`).
        app.live_resizing = true;
        defer app.live_resizing = false;
        _ = app.frame(top) catch |e| app.frameError(e);
    }

    /// The function `tick` of `setLiveResize`: during the live resize, the
    /// work that other threads posted (`inbox_drain`), such as a new frame
    /// of a web view at the new size, then a frame of the window when it
    /// changed. The loop of ztk does not run during the modal loop of the
    /// system, so this is the only way such work runs during a drag.
    pub fn liveTick(ctx: *anyopaque, w: *platform_mod.Window) void {
        const app: *App = @ptrCast(@alignCast(ctx));
        if (app.inbox_pending.swap(false, .acquire)) {
            if (app.inbox_drain) |f| _ = f(app);
        }
        const top = app.topOfWindow(w) orelse return;
        app.live_resizing = true;
        defer app.live_resizing = false;
        _ = app.frame(top) catch |e| app.frameError(e);
    }

    /// The function of `setAccessTree`: the accessible nodes of the
    /// window `w`, for the screen readers of the system.
    pub fn accessTree(ctx: *anyopaque, w: *platform_mod.Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(platform_mod.AccessNode)) void {
        const app: *App = @ptrCast(@alignCast(ctx));
        const top = app.topOfWindow(w) orelse return;
        @import("a11y.zig").collect(gpa, top, out) catch out.clearRetainingCapacity();
    }

    /// The function `root` of `setAccessTree`: the node of the window `w`.
    pub fn accessRoot(ctx: *anyopaque, w: *platform_mod.Window) ?platform_mod.AccessNode {
        const app: *App = @ptrCast(@alignCast(ctx));
        const top = app.topOfWindow(w) orelse return null;
        return @import("a11y.zig").windowNode(top);
    }

    /// The function of `setDropTest`: the types of the drop target at a
    /// point of the window `w`.
    pub fn dropTest(ctx: *anyopaque, w: *platform_mod.Window, x: f32, y: f32, offer: platform_mod.DropTypes) platform_mod.DropTypes {
        const app: *App = @ptrCast(@alignCast(ctx));
        const top = app.topOfWindow(w) orelse return .{};
        return @import("dnd.zig").typesAt(app, top, x, y, offer);
    }

    /// The function `act` of `setAccessTree`: runs `PATH invoke` for the
    /// button, the check box, the radio button, or the switch with the id
    /// `id`, or posts the menu of a menubutton, in the window `w`, as a
    /// click does. Another widget with one of these roles from
    /// `ztk::accessible`, such as a frame, has no `invoke`: it gets the
    /// click itself. A line of a drawn menu does what a click on it does.
    /// An error of the script is a background error.
    pub fn accessAct(ctx: *anyopaque, w: *platform_mod.Window, id: u64) bool {
        const app: *App = @ptrCast(@alignCast(ctx));
        const top = app.topOfWindow(w) orelse return false;
        const a11y = @import("a11y.zig");
        const target = a11y.find(top, id) orelse {
            const line = a11y.findLine(top, id) orelse return false;
            const own = line.menu.app;
            return childapp.call(app, own, true, accessLine, .{ own, line, if (own == app) top else own.root.? });
        };
        // A widget of a guest does its action in its own app.
        return childapp.call(app, target.app, true, accessPress, .{ target.app, target });
    }

    fn accessLine(app: *App, line: @import("a11y.zig").Line, top: *Widget) ztcl.Error!bool {
        app.enter();
        defer app.leave();
        return @import("widgets/menudraw.zig").press(line.menu, top, line.index) catch |e| {
            app.backgroundError(e);
            return true;
        };
    }

    fn accessPress(app: *App, target: *Widget) ztcl.Error!bool {
        const a11y = @import("a11y.zig");
        if (target.state.disabled) return false;
        // A menubutton has no `invoke`: its key posts the menu.
        if (std.mem.endsWith(u8, target.class.command, "menubutton")) {
            _ = app.it.evalWords(&.{ .{ .str = "::ztk::priv::menubutton" }, .{ .str = "key" }, .{ .str = target.path } }) catch |e| app.backgroundError(e);
            return true;
        }
        if (!a11y.pressable(target.class.role)) {
            if (!a11y.pressable(a11y.roleOf(target))) return false;
            app.accessClick(target) catch |e| app.backgroundError(e);
            return true;
        }
        const verb = if (std.mem.eql(u8, target.class.role, "switch")) "toggle" else "invoke";
        _ = app.it.evalWords(&.{ .{ .str = target.path }, .{ .str = verb } }) catch |e| app.backgroundError(e);
        return true;
    }

    /// A click of the first button in the middle of a widget, sent to the
    /// widget itself: another widget over it, or a scroll, does not matter.
    fn accessClick(app: *App, target: *Widget) ztcl.Error!void {
        // The path stays valid if a script of the widget deletes it.
        const path = try app.it.alloc().dupe(u8, target.path);
        const x: ztcl.Value = .{ .int = @divTrunc(target.geom.w, 2) };
        const y: ztcl.Value = .{ .int = @divTrunc(target.geom.h, 2) };
        // With no <Leave>, a widget that lights up below the pointer stays lit.
        for ([_][]const u8{ "<Enter>", "<ButtonPress-1>", "<ButtonRelease-1>", "<Leave>" }) |ev| {
            if (app.find(path) == null) return;
            _ = try app.it.evalWords(&.{ .{ .str = "event" }, .{ .str = "generate" }, .{ .str = path }, .{ .str = ev }, .{ .str = "-x" }, x, .{ .str = "-y" }, y });
        }
    }

    /// The widget with a text value for the id `id` in the window `w`:
    /// an entry, a combobox, or a spinbox.
    fn accessValueWidget(app: *App, w: *platform_mod.Window, id: u64) ?*Widget {
        const top = app.topOfWindow(w) orelse return null;
        const target = @import("a11y.zig").find(top, id) orelse return null;
        for ([_][]const u8{ "text field", "combo box", "spin button" }) |r| {
            if (std.mem.eql(u8, r, target.class.role)) return target;
        }
        return null;
    }

    /// The widget with a text for the id `id` in the window `w`. The one
    /// with the focus comes first: a reader asks for its text at each key,
    /// and a search of a large window takes longer than the answer.
    fn accessTextWidget(app: *App, w: *platform_mod.Window, id: u64) ?*Widget {
        const a11y = @import("a11y.zig");
        const top = app.topOfWindow(w) orelse return null;
        if (app.focus.current) |f| if (f.mapped and a11y.idFor(f) == id and f.toplevel() == top) return f;
        return a11y.find(top, id);
    }

    /// The function `edit` of `setAccessTree`.
    pub fn accessEdit(ctx: *anyopaque, w: *platform_mod.Window, id: u64) ?platform_mod.AccessEdit {
        const app: *App = @ptrCast(@alignCast(ctx));
        return @import("a11ytext.zig").editOf(app.accessTextWidget(w, id) orelse return null);
    }

    /// The function `span` of `setAccessTree`.
    pub fn accessSpan(ctx: *anyopaque, w: *platform_mod.Window, id: u64, unit: platform_mod.AccessUnit, at: u32, end: u32, gpa: std.mem.Allocator) ?platform_mod.AccessSpan {
        const app: *App = @ptrCast(@alignCast(ctx));
        return @import("a11ytext.zig").spanOf(app.accessTextWidget(w, id) orelse return null, unit, at, end, gpa);
    }

    /// The function `value` of `setAccessTree`: the result of `PATH get`.
    pub fn accessValue(ctx: *anyopaque, w: *platform_mod.Window, id: u64, gpa: std.mem.Allocator) ?platform_mod.AccessValue {
        const app: *App = @ptrCast(@alignCast(ctx));
        const target = app.accessValueWidget(w, id) orelse return null;
        const read_only = target.state.disabled or target.state.readonly;
        if (@import("a11ytext.zig").isPassword(target)) return .{ .text = gpa.alloc(u8, 0) catch return null, .read_only = read_only, .password = true };
        const none: ?[]u8 = null;
        const text = childapp.call(app, target.app, none, accessGet, .{ target.app, target, gpa }) orelse return null;
        return .{ .text = text, .read_only = read_only };
    }

    fn accessGet(app: *App, target: *Widget, gpa: std.mem.Allocator) ztcl.Error!?[]u8 {
        const got = try app.it.evalWords(&.{ .{ .str = target.path }, .{ .str = "get" } });
        return try gpa.dupe(u8, try app.it.str(got));
    }

    /// The function `set_value` of `setAccessTree`: replaces the text
    /// with `PATH delete 0 end` and `PATH insert 0 TEXT`.
    pub fn accessSetValue(ctx: *anyopaque, w: *platform_mod.Window, id: u64, text: []const u8) bool {
        const app: *App = @ptrCast(@alignCast(ctx));
        const target = app.accessValueWidget(w, id) orelse return false;
        if (target.state.disabled or target.state.readonly) return false;
        return childapp.call(app, target.app, false, accessWrite, .{ target.app, target, text });
    }

    fn accessWrite(app: *App, target: *Widget, text: []const u8) ztcl.Error!bool {
        // The path stays valid if a script of the widget deletes it.
        const path = try app.it.alloc().dupe(u8, target.path);
        _ = app.it.evalWords(&.{ .{ .str = path }, .{ .str = "delete" }, .{ .str = "0" }, .{ .str = "end" } }) catch |e| {
            app.backgroundError(e);
            return false;
        };
        _ = app.it.evalWords(&.{ .{ .str = path }, .{ .str = "insert" }, .{ .str = "0" }, .{ .str = text } }) catch |e| {
            app.backgroundError(e);
            return false;
        };
        return true;
    }

    /// Adds the commands, the root widget, the render thread, and the theme.
    fn start(app: *App, opts: Options) !void {
        const gpa = app.gpa;
        if (app.it.findCommand("trace")) |c| {
            if (c.impl == .native) app.trace_native = c.impl.native;
        }
        app.skin = if (opts.ember) themes.ember else null;
        // Only the main app keeps the samples of its frames.
        if (app.it.parent == null) {
            const g = try gpa.create(stats_mod.Rings);
            g.* = .{};
            app.stats.rings = g;
        }
        try cmds.register(app);
        try app.shareBindings();
        {
            const mode: render_thread.Mode = if (app.guest == null and app.platform.thread_safe_draw and opts.io != null) opts.render_mode else .inline_draw;
            // Only the main app reports its draw times (ztk#2449).
            app.render = try render_thread.RenderThread.initWith(gpa, opts.io orelse undefined, mode, app.platform.target(app.window.?), app.it.parent == null);
            app.render_ready = true;
            app.window.?.render.store(app.render, .release);
            // The app of a child interpreter makes the thread of a new
            // window when it needs one: a thread less for each child.
            if (app.render.mode == .threaded and app.it.parent == null) {
                const spare = try render_thread.RenderThread.initWith(gpa, app.render.io, .threaded, idle_target, false);
                app.render_pool.append(gpa, spare) catch spare.deinit();
            }
        }
        _ = try app.styles.addStatic(.base, "base", @embedFile("themes/base.css"));
        // The default look is Ember: the modern sheet with the sheet of
        // Ember over it. `ztk::style theme modern` gives the sheet of the
        // platform in its place.
        app.theme_sheet = try app.styles.addStatic(.theme, "modern", @embedFile("themes/modern.css"));
        if (app.skin) |k| {
            try app.addSkinSheet(k);
        } else {
            app.platform_sheet = try app.addPlatformSheet();
        }
    }

    /// Adds the sheet of the theme `k` of `themes.list`, and reads the
    /// font files of its `@font-face` rules.
    fn addSkinSheet(app: *App, k: u8) !void {
        const th = themes.list[k];
        app.skin_sheet = try app.styles.addStatic(.platform, th.name, th.css);
        try style_mod.loadBuiltinFonts(app, app.skin_sheet);
    }

    /// The platform sheet of the modern theme: the native look of the
    /// platform (Fluent on Windows), or the sheet of Linux.
    fn addPlatformSheet(app: *App) !u32 {
        const look = app.platform.nativeLook() orelse "";
        if (std.mem.eql(u8, look, "windows")) return app.styles.addStatic(.platform, "fluent-windows", @embedFile("themes/fluent-windows.css"));
        if (std.mem.eql(u8, look, "macos")) return app.styles.addStatic(.platform, "aqua-macos", @embedFile("themes/aqua-macos.css"));
        return app.styles.addStatic(.platform, "modern-linux", @embedFile("themes/modern-linux.css"));
    }

    /// Adds or removes the cursors that a web page has: the hand over a
    /// control that acts on a click (`ztk::style cursors web|tk`).
    pub fn setWebCursors(app: *App, on: bool) !void {
        if (on == (app.web_cursor_sheet != 0)) return;
        if (on) {
            app.web_cursor_sheet = try app.styles.addStatic(.platform, "web-cursors", @embedFile("themes/web-cursors.css"));
        } else {
            app.styles.remove(app.web_cursor_sheet);
            app.web_cursor_sheet = 0;
        }
    }

    /// Sets `--system-accent` to the accent of the system, in a sheet of
    /// its own that a change of the accent replaces.
    fn setAccentSheet(app: *App, accent: ?geom.Color) void {
        if (app.accent_sheet != 0) app.styles.remove(app.accent_sheet);
        app.accent_sheet = 0;
        const c = accent orelse return;
        var buf: [64]u8 = undefined;
        const text = std.fmt.bufPrint(&buf, ":root {{ --system-accent: #{x:0>2}{x:0>2}{x:0>2}; }}", .{ c.r, c.g, c.b }) catch return;
        app.accent_sheet = app.styles.add(.platform, "system-accent", text) catch 0;
    }

    /// Gives the colors of a contrast theme to the styles as the variables
    /// `--system-canvas`, `--system-canvas-text`, and the others, after
    /// the system colors of CSS. With no colors, the sheet goes.
    fn setContrastSheet(app: *App, colors: ?platform_mod.Appearance.ContrastColors) void {
        if (app.contrast_sheet != 0) app.styles.remove(app.contrast_sheet);
        app.contrast_sheet = 0;
        const cc = colors orelse return;
        var buf: [512]u8 = undefined;
        var w: std.Io.Writer = .fixed(&buf);
        w.writeAll(":root {") catch return;
        inline for (@typeInfo(platform_mod.Appearance.ContrastColors).@"struct".field_names) |field| {
            const c = @field(cc, field);
            var name: [field.len]u8 = field[0..].*;
            std.mem.replaceScalar(u8, &name, '_', '-');
            w.print(" --system-{s}: #{x:0>2}{x:0>2}{x:0>2};", .{ &name, c.r, c.g, c.b }) catch return;
        }
        w.writeAll(" }") catch return;
        app.contrast_sheet = app.styles.add(.platform, "system-contrast", w.buffered()) catch 0;
    }

    /// Changes the theme sheets to the look of a theme of Tk (`tk`), the
    /// modern look, or a theme of `themes.list` (`skin`), such as Ember. A
    /// theme of the list is the same on each platform: its sheet takes the
    /// place of the sheet of the platform, over the modern sheet. Each
    /// theme of Tk has the sheet of the classic look, and `default`,
    /// `clam`, and `alt` add the colors and borders of their own.
    pub fn setLook(app: *App, tk: ?TkLook, skin: ?u8) !void {
        const classic = tk != null;
        const want: ?u8 = if (classic) null else skin;
        if (std.meta.eql(tk, app.tk_look) and std.meta.eql(want, app.skin)) return;
        if (app.theme_sheet != 0) app.styles.remove(app.theme_sheet);
        if (app.platform_sheet != 0) app.styles.remove(app.platform_sheet);
        if (app.skin_sheet != 0) app.styles.remove(app.skin_sheet);
        app.theme_sheet = 0;
        app.platform_sheet = 0;
        app.skin_sheet = 0;
        app.classic_look = classic;
        app.tk_look = tk;
        if (std.mem.eql(u8, @import("wm.zig").windowingOf(app), "win32")) {
            var wi = app.widgets.valueIterator();
            while (wi.next()) |w| @import("options.zig").refreshDefaults(w.*, app.it);
        }
        app.fonts.setWholeAdvances(classic);
        app.fonts.setTkFaces(classic);
        app.skin = want;
        if (tk) |t| {
            const classic_css = @embedFile("themes/classic.css");
            const text = switch (t) {
                .classic => classic_css,
                .default => classic_css ++ @embedFile("themes/tk-default.css"),
                .clam => classic_css ++ @embedFile("themes/tk-default.css") ++ @embedFile("themes/tk-clam.css"),
                .alt => classic_css ++ @embedFile("themes/tk-default.css") ++ @embedFile("themes/tk-alt.css"),
            };
            app.theme_sheet = try app.styles.addStatic(.theme, @tagName(t), text);
        } else {
            app.theme_sheet = try app.styles.addStatic(.theme, "modern", @embedFile("themes/modern.css"));
            if (want) |k| {
                try app.addSkinSheet(k);
            } else {
                app.platform_sheet = try app.addPlatformSheet();
            }
        }
    }

    fn idleDraw(_: *anyopaque, _: *const scene_mod.Frame) anyerror!void {}

    /// The target of a render thread in the pool. It draws nothing.
    pub const idle_target: render_thread.Target = .{ .ctx = @ptrCast(@constCast(&max_frame)), .draw = idleDraw };

    /// A render thread for a new window: one from the pool, or a new one.
    pub fn takeRender(app: *App, mode: render_thread.Mode, target: render_thread.Target) !*render_thread.RenderThread {
        if (mode == .threaded) if (app.render_pool.pop()) |r| {
            r.retarget(target);
            return r;
        };
        return render_thread.RenderThread.initWith(app.gpa, app.render.io, mode, target, false);
    }

    /// Gives the render thread of a closed window back to the pool, or ends it.
    pub fn giveRender(app: *App, r: *render_thread.RenderThread) void {
        if (r.mode == .threaded and app.render_pool.items.len < 4 and !app.closing) {
            r.retarget(idle_target);
            app.render_pool.append(app.gpa, r) catch r.deinit();
            return;
        }
        r.deinit();
    }

    pub fn deinit(app: *App) void {
        const names = &@import("base/tkcolors.zig").system_names;
        if (names.*) |n| if (n.ctx == @as(*anyopaque, app)) {
            names.* = null;
        };
        // The apps of child interpreters end before the first app.
        if (app.hub_owned) @import("childapp.zig").endOthers(app);
        app.closing = true;
        app.a11y_log.deinit(app.gpa);
        if (app.stats.rings) |g| app.gpa.destroy(g);
        app.stats.rings = null;
        if (app.chan_wake) |cw| cw.deinit(app.gpa);
        app.atoms.deinit(app.gpa);
        app.record_scratch.deinit(app.gpa);
        if (app.splash) |*sp| sp.deinit(app.gpa);
        app.splash = null;
        // A thread that sends after this point wakes no freed app.
        if (comptime ztcl.thread.supported) {
            if (app.hook_worker != null) _ = ztcl.thread.setMessageHook(app.it, null, null);
        }
        app.dbg.deinit(app.gpa);
        @import("toast.zig").deinit(app);
        app.share.deinit(app.gpa);
        // The render thread draws no held frame into a window that goes away.
        if (app.render_ready) {
            if (app.window) |win| win.render.store(null, .release);
            app.render.retarget(idle_target);
        }
        @import("widgets/menupop.zig").dropAll(app);
        @import("popover.zig").dropAll(app);
        if (app.root) |r| widget.destroy(r);
        // A widget that has no root (a failed init) still needs a free.
        // The window goes away here, after the render thread finished its frames.
        app.sweepAll();
        if (app.render_ready) {
            if (app.window) |win| win.render.store(null, .release);
            app.render.deinit();
        }
        app.render_ready = false;
        for (app.render_pool.items) |r| r.deinit();
        app.render_pool.deinit(app.gpa);
        app.widgets.deinit(app.gpa);
        app.menu_ids.deinit(app.gpa);
        app.classes.deinit(app.gpa);
        app.clipboard.deinit(app.gpa);
        app.named_fonts.deinit(app.gpa);
        app.option_db.deinit(app.gpa);
        for (app.virtual_events.items) |d| bind.freeVirtual(app.gpa, d);
        app.virtual_events.deinit(app.gpa);
        app.text_input.deinit(app.gpa);
        app.osk.deinit(app.gpa);
        app.trays.deinit(app);
        if (app.game) |g| g.deinit(app);
        app.hotkeys.deinit(app);
        app.shortcuts.deinit(app.gpa);
        app.documents.deinit(app);
        app.attribs.deinit(app);
        app.doc_controller.deinit(app.gpa);
        app.dnd.deinit(app);
        while (app.handles) |h| {
            app.handles = h.next;
            app.gpa.destroy(h);
        }
        if (app.it.user == @as(?*anyopaque, app)) app.it.user = null;
        app.loop.deinit();
        for (app.bg_queue.items) |e| e.free(app.gpa);
        app.bg_queue.deinit(app.gpa);
        app.styles.deinit();
        app.ttk.deinit(app.gpa);
        app.bindings.deinit();
        app.anims.deinit(app.gpa);
        anim.deinit(app);
        app.opt_anims.deinit(app.gpa);
        app.images.deinit(app.gpa);
        for (app.pictures.keys(), app.pictures.values()) |k, v| {
            v.deinit(app.gpa);
            app.gpa.destroy(v);
            app.gpa.free(k);
        }
        app.pictures.deinit(app.gpa);
        app.file_bitmaps.deinit(app.gpa);
        app.fonts.deinit();
        app.layer_cache.deinit(app.gpa);
        app.own_atlas.deinit();
        app.wm.deinit(app.gpa);
        var menus = app.menu_wm.valueIterator();
        while (menus.next()) |st| {
            st.*.deinit(app.gpa);
            app.gpa.destroy(st.*);
        }
        app.menu_wm.deinit(app.gpa);
        if (app.style_root) |r| app.gpa.free(r);
        app.events.deinit(app.gpa);
        for (app.gen_queue.items) |words| freeWords(app.gpa, words);
        app.gen_queue.deinit(app.gpa);
        for (app.focus_queue.items) |e| app.gpa.free(e.path);
        app.focus_queue.deinit(app.gpa);
        app.embed_records.deinit(app.gpa);
        app.tops.deinit(app.gpa);
        @import("grab.zig").deinit(app);
        app.gpa.free(app.root_class);
        app.gpa.free(app.app_name);
        app.hub.remove(app);
        // The owner goes last: the apps of child interpreters end first.
        if (app.hub_owned) app.hub.destroy();
        app.gpa.destroy(app);
    }

    /// The class bindings of the library go to the hub: the first app
    /// gives its own, and each later app frees the tags that are the same
    /// and reads them from the hub. A change of a tag in one app copies
    /// the tag into that app first (`bind.Table`, ztk#2449).
    fn shareBindings(app: *App) !void {
        if (app.hub.binds) |b| return app.bindings.dedupe(b);
        if (!app.hub_owned) return;
        const b = try app.hub.gpa.create(bind.Table);
        b.* = bind.Table.init(app.hub.gpa);
        app.hub.binds = b;
        try app.bindings.share(b);
    }

    /// The App of an interpreter. It reads the `user` field of the
    /// interpreter, which a script cannot change.
    pub fn of(it: *ztcl.Interp) *App {
        return @ptrCast(@alignCast(it.user.?));
    }

    /// The widget of a path, when it is alive.
    pub fn find(app: *App, path: []const u8) ?*Widget {
        const w = app.widgets.get(path) orelse return null;
        return if (w.alive() and !w.sealed) w else null;
    }

    /// The widget of a path, also when it is in the state `destroying`.
    pub fn lookup(app: *App, path: []const u8) ?*Widget {
        const w = app.widgets.get(path) orelse return null;
        return if (w.sealed) null else w;
    }

    /// `lookup` for a command that asks about a window, or the error of a
    /// bad path. In a `<Destroy>` binding the window is still there for it,
    /// as in Tk.
    pub fn anyWindow(app: *App, path: []const u8) ztcl.Error!*Widget {
        return app.lookup(path) orelse @import("options.zig").badWindow(app.it, path);
    }

    /// Starts a stretch of Zig code that holds widget pointers across a
    /// script. Each path into widget code calls it. A widget that a script
    /// deletes stays in memory until the outermost `leave`.
    pub fn enter(app: *App) void {
        app.callback_depth += 1;
    }

    /// Ends what `enter` started. The outermost `leave` frees the dead widgets.
    /// Call it with `defer`, so that an error path also runs it.
    pub fn leave(app: *App) void {
        app.callback_depth -= 1;
        if (app.callback_depth != 0) return;
        widget.dropGoneKeys(app);
        app.sweepAll();
    }

    /// Reads a file for `ztk::style load`, up to 1 MiB. See `readAppFile`.
    pub fn readFile(app: *App, path: []const u8, a: std.mem.Allocator) ![]u8 {
        return app.readAppFile(path, a, 1 << 20);
    }

    /// The part of a full path on the disk after the style folder, as the
    /// real paths of both give it, or null when the file is outside the
    /// folder or does not exist. A script that makes the path of its sheet
    /// from `info script` can spell the folder in another way than the
    /// embedder (ztk#952).
    pub fn styleRel(app: *App, path: []const u8, a: std.mem.Allocator) !?[]u8 {
        // The browser build has the style sheets that the page gives, by
        // their names: a full path of the script, such as the folder of a
        // project example, names the sheet by its last part (ztk#2424).
        if (comptime @import("builtin").os.tag == .freestanding) {
            const f = app.virtual_file orelse return null;
            const base = std.fs.path.basename(path);
            if (f(base) == null) return null;
            return try a.dupe(u8, base);
        }
        const io = app.io orelse return error.NoIo;
        const root = app.style_root orelse return error.NoIo;
        const dir = std.Io.Dir.cwd();
        const real_root = dir.realPathFileAlloc(io, root, a) catch return null;
        defer a.free(real_root);
        const real = dir.realPathFileAlloc(io, path, a) catch return null;
        defer a.free(real);
        const root_sep = real_root.len > 0 and std.fs.path.isSep(real_root[real_root.len - 1]);
        if (real.len <= real_root.len or !std.mem.startsWith(u8, real, real_root)) return null;
        if (!root_sep and !std.fs.path.isSep(real[real_root.len])) return null;
        const from = if (root_sep) real_root.len else real_root.len + 1;
        const rel = try a.dupe(u8, real[from..]);
        // The name of a sheet has slashes on each system.
        if (comptime @import("builtin").os.tag == .windows) std.mem.replaceScalar(u8, rel, '\\', '/');
        return rel;
    }

    /// Reads a file of the app, up to `limit` bytes. The real path of the
    /// file, with each symbolic link resolved, must be inside the real path
    /// of the style folder. A path of a mount of ztcl, such as
    /// `//zipfs:/app/a.css`, comes from the mount.
    pub fn readAppFile(app: *App, path: []const u8, a: std.mem.Allocator, limit: usize) ![]u8 {
        // The browser build has no files: the page gives each style sheet by its name.
        if (comptime @import("builtin").os.tag == .freestanding) {
            const f = app.virtual_file orelse return error.NoIo;
            const text = f(std.fs.path.basename(path)) orelse return error.FileNotFound;
            if (text.len > limit) return error.StreamTooLong;
            return a.dupe(u8, text);
        }
        // An app in one file (`appbin.zig`) has its style sheets in its payload.
        if (ztcl.vfs.isOurs(path)) {
            const hit = (ztcl.vfs.find(app.it, path) catch return error.FileNotFound) orelse return error.FileNotFound;
            const bytes = ztcl.vfs.read(app.it, hit, "read", path) catch return error.FileNotFound;
            if (bytes.len > limit) return error.StreamTooLong;
            return a.dupe(u8, bytes);
        }
        const io = app.io orelse return error.NoIo;
        const root = app.style_root orelse return error.NoIo;
        const dir = std.Io.Dir.cwd();
        const real_root = try dir.realPathFileAlloc(io, root, a);
        defer a.free(real_root);
        const real = try dir.realPathFileAlloc(io, path, a);
        defer a.free(real);
        // A root that ends with a separator is "/" (or a drive on Windows).
        const root_sep = real_root.len > 0 and std.fs.path.isSep(real_root[real_root.len - 1]);
        const inside = real.len > real_root.len and std.mem.startsWith(u8, real, real_root) and (root_sep or std.fs.path.isSep(real[real_root.len]));
        if (!inside) return error.OutsideStyleFolder;
        return dir.readFileAlloc(io, real, a, .limited(limit));
    }

    /// Makes the style of a widget valid, and the styles of its ancestors first.
    pub fn ensureStyle(app: *App, w: *widget.Widget) void {
        if (app.styles.generation != app.style_gen) app.markAllStyle();
        if (!w.dirty.style) return;
        if (w.parent) |p| app.ensureStyle(p);
        app.computeOne(w);
    }

    /// Takes the options of the rasterizer from the font render settings
    /// of the desktop (ztk#2170). A change starts the glyph page again, so
    /// each window paints again with the new glyphs.
    pub fn followFontRender(app: *App) void {
        const s = app.platform.fontRender() orelse return;
        var g = s.glyphs();
        // Gray glyphs on a target that cannot draw subpixel glyphs.
        if (!app.platform.vtable.lcd_text) g.rgba = .none;
        if (!app.atlas.setGlyphs(g)) return;
        const dirty: widget.Dirty = .{ .style = false, .measure = false, .layout = false, .paint = true };
        if (app.root) |r| r.invalidate(dirty);
        for (app.tops.items) |t| t.invalidate(dirty);
    }

    /// Follows a change of the colors of the system of Windows (ztk#2521):
    /// each option that names one, such as `-background SystemHighlight`,
    /// gets the new color, the settings of `ttk::style` that name one are
    /// made again, and the styles compute again, with the colors of
    /// classic.css. Tk reads such a color of a classic widget once, when
    /// it is set; its themed widgets follow a change.
    pub fn followSystemColors(app: *App) void {
        var now: [25]?geom.Color = undefined;
        for (&now, 0..) |*c, i| c.* = app.platform.systemColor(@intCast(i));
        if (std.meta.eql(now, app.system_colors)) return;
        app.system_colors = now;
        const tkcolors = @import("base/tkcolors.zig");
        var it = app.widgets.valueIterator();
        while (it.next()) |w| {
            for (w.*.opts) |*slot| {
                if (!slot.set or slot.value != .color or !tkcolors.isSystemName(slot.text)) continue;
                if (geom.Color.parseTk(slot.text)) |c| slot.value = .{ .color = c };
            }
        }
        @import("ttk/style.zig").systemColorsChanged(app);
        app.styles.generation +%= 1;
        const dirty: widget.Dirty = .{ .style = true, .measure = false, .layout = false, .paint = true };
        if (app.root) |r| r.invalidate(dirty);
        for (app.tops.items) |t| t.invalidate(dirty);
    }

    /// Reads the dark mode and the accent color of the system, and restyles
    /// each widget when the scheme changed.
    pub fn followSystem(app: *App) void {
        const a = app.platform.appearance() orelse return;
        const scale: f64 = std.math.clamp(a.font_scale, 0.5, 4);
        if (scale != app.font_scale) {
            // The named fonts and the root size of the styles follow the
            // size of text of the system. A size in a -font value stays.
            app.font_scale = scale;
            app.env.root_font_size = @floatCast(13 * scale);
            app.env.font_scale = @floatCast(scale);
            app.styles.generation +%= 1;
            if (app.root) |r| r.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
            for (app.tops.items) |t| t.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
        }
        app.system_reads = a.reads;
        if (!std.meta.eql(a.contrast_colors, app.contrast_colors)) {
            // The colors of a contrast theme apply at once.
            app.contrast_colors = a.contrast_colors;
            app.setContrastSheet(a.contrast_colors);
            if (app.root) |r| r.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
            for (app.tops.items) |t| t.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
        }
        if (a.more_contrast != app.env.more_contrast or a.less_transparency != app.env.less_transparency) {
            // The rules of `prefers-contrast` and
            // `prefers-reduced-transparency` apply at once.
            app.env.more_contrast = a.more_contrast;
            app.env.less_transparency = a.less_transparency;
            app.restyleAll();
        }
        if (a.legacy_scrollbars != app.env.legacy_scrollbars) {
            // The scroll bars follow the setting of the system at once.
            app.env.legacy_scrollbars = a.legacy_scrollbars;
            app.styles.generation +%= 1;
            if (app.root) |r| r.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
            for (app.tops.items) |t| t.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
        }
        const same_accent = if (app.accent) |x| (if (a.accent) |y| x.r == y.r and x.g == y.g and x.b == y.b else false) else a.accent == null;
        app.accent = a.accent;
        if (!same_accent) {
            app.setAccentSheet(a.accent);
            if (a.dark == app.env.dark or app.scheme_set) {
                if (app.root) |r| r.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
                for (app.tops.items) |t| t.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
                return;
            }
        }
        if (app.scheme_set) return;
        app.setScheme(a.dark);
    }

    /// Sets the color scheme, restyles each widget, and sends
    /// `<<SchemeChanged>>` to `.` when the scheme changed.
    pub fn setScheme(app: *App, dark: bool) void {
        if (dark == app.env.dark) return;
        app.env.dark = dark;
        app.schemeChanged();
        // A script follows the change with `<<SchemeChanged>>` on `.`;
        // `ztk::style scheme` gives the new scheme.
        if (app.root) |r| app.virtualEvent(r, "SchemeChanged");
    }

    /// Gives the window `top` a color scheme of its own, or the scheme of
    /// its parent with null. The windows below it follow. Sends
    /// `<<SchemeChanged>>` to `top` when the scheme that it shows changed.
    pub fn setWindowScheme(app: *App, top: *Widget, own: ?bool) void {
        if (std.meta.eql(top.own_dark, own)) return;
        const before = top.dark();
        top.own_dark = own;
        app.schemeChanged();
        if (top.dark() != before) app.virtualEvent(top, "SchemeChanged");
    }

    /// Gives each window its title bar and its styles after a change of a scheme.
    fn schemeChanged(app: *App) void {
        // The title bars of the system follow the scheme. On a phone the
        // icons of the system bars follow the background (`barsFollow`).
        if (!app.platform.touch) {
            if (app.window) |w| app.platform.setWindowDark(w, if (app.root) |r| r.dark() else app.env.dark);
            for (app.tops.items) |t| if (app.winOf(t)) |w| app.platform.setWindowDark(w, t.dark());
        }
        app.styles.generation +%= 1;
        if (app.root) |r| r.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
        for (app.tops.items) |t| t.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
    }

    /// Takes the setting of the system for less motion, unless the script
    /// chose with `ztk::animate reduce`.
    /// The rules of `prefers-reduced-motion` follow the system in each case.
    pub fn followMotion(app: *App) void {
        const r = app.platform.reducedMotion() orelse return;
        app.system_reads_motion = true;
        if (r != app.env.less_motion) {
            app.env.less_motion = r;
            app.restyleAll();
        }
        if (app.reduce_motion_set) return;
        if (r == app.reduce_motion) return;
        app.reduce_motion = r;
        app.requestFrame();
    }

    /// Restyles each widget for a change of a setting of accessibility,
    /// and sends `<<AccessibilityChanged>>` to `.`, so a script can
    /// follow it in the colors of a canvas.
    fn restyleAll(app: *App) void {
        app.styles.generation +%= 1;
        const all: widget.Dirty = .{ .style = true, .measure = true, .layout = true, .paint = true };
        if (app.root) |r| r.invalidate(all);
        for (app.tops.items) |t| t.invalidate(all);
        if (app.root) |r| app.virtualEvent(r, "AccessibilityChanged");
    }

    /// The picture of `ztk::draw` with the name, or null.
    pub fn picture(app: *App, name: []const u8) ?*@import("draw/draw.zig").Picture {
        return app.pictures.get(name);
    }

    /// Makes an empty picture with the name. error.PictureExists when the
    /// app has one with the name.
    pub fn createPicture(app: *App, name: []const u8) !*@import("draw/draw.zig").Picture {
        if (app.pictures.contains(name)) return error.PictureExists;
        const key = try app.gpa.dupe(u8, name);
        errdefer app.gpa.free(key);
        const pic = try app.gpa.create(@import("draw/draw.zig").Picture);
        pic.* = .{};
        errdefer app.gpa.destroy(pic);
        try app.pictures.put(app.gpa, key, pic);
        return pic;
    }

    /// Removes the picture with the name; false when there is none.
    pub fn deletePicture(app: *App, name: []const u8) bool {
        const kv = app.pictures.fetchSwapRemove(name) orelse return false;
        kv.value.deinit(app.gpa);
        app.gpa.destroy(kv.value);
        app.gpa.free(kv.key);
        app.picturesChanged();
        return true;
    }

    /// Paints each canvas again after a change of a picture: an item of
    /// a canvas can show it.
    pub fn picturesChanged(app: *App) void {
        var wi = app.widgets.valueIterator();
        while (wi.next()) |w| if (std.mem.eql(u8, w.*.class.command, "canvas")) w.*.invalidate(.{ .paint = true });
    }

    fn markAllStyle(app: *App) void {
        app.style_gen = app.styles.generation;
        var it = app.widgets.valueIterator();
        while (it.next()) |w| {
            w.*.dirty.style = true;
            w.*.dirty.sheet = true;
        }
    }

    fn keepPadding(new: *style_mod.Style, old: *const style_mod.Style) void {
        const pc = new.flex.pct.padding;
        if (pc[0] >= 0) new.padding.top = old.padding.top;
        if (pc[1] >= 0) new.padding.right = old.padding.right;
        if (pc[2] >= 0) new.padding.bottom = old.padding.bottom;
        if (pc[3] >= 0) new.padding.left = old.padding.left;
    }

    fn computeOne(app: *App, w: *widget.Widget) void {
        defer if (w.class.restyled) |f| f(w);
        const parent_style: ?*const style_mod.Style = if (w.parent) |p| &p.style else null;
        // `@media (-ztk-platform: NAME)` follows the windowing system of
        // Tk: windows for win32, macos for aqua, linux for x11.
        const ws = @import("wm.zig").windowingOf(app);
        app.env.platform = if (std.mem.eql(u8, ws, "win32")) "windows" else if (std.mem.eql(u8, ws, "aqua")) "macos" else "linux";
        const vars = app.styles.vars_gen;
        // The style from which `@starting-style` starts a new widget. It comes
        // before the true one, as `compute` keeps the variables of the widget.
        const first: ?style_mod.Style = if (!w.styled and app.styles.has_starting) first: {
            var env = app.env;
            env.starting = true;
            break :first app.styles.compute(w, null, parent_style, env);
        } else null;
        var new = app.styles.compute(w, null, parent_style, app.env);
        const opens = app.styles.reach(w);
        // A class or a state can open a rule such as `.wide Label`, or
        // change a variable, with the same style of this widget.
        const below = w.styled and (opens != w.reach or app.styles.vars_gen != vars);
        w.reach = opens;
        // A side of the padding in percent keeps the size that the flex
        // or grid layout gave it, until the next layout (ztk#2281).
        if (w.styled) keepPadding(&new, &w.style);
        const now = app.platform.nowUs();
        // A change of the stylesheets, such as a switch of the theme,
        // shows at once in each widget (#938). A transition would show
        // the old colors in a snapshot after `update`, and a label and a
        // button of one window would change at different times.
        const sheet = w.dirty.sheet;
        w.dirty.sheet = false;
        if (!new.eql(anim.target(app, w)) or !w.styled) {
            const old = anim.target(app, w).*;
            w.style = new;
            // A widget that has no style yet does not animate, but from
            // the style that `@starting-style` gives it: so it can fade in.
            if (w.styled) {
                if (sheet) anim.cut(app, w) else anim.start(app, w, &old, &new, now) catch {};
            } else if (first) |*f| {
                if (new.transition.any() and !f.eql(&new)) anim.start(app, w, f, &new, now) catch {};
            }
            w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            // The flex properties of an item change the layout of its container.
            if (w.parent) |p| if (!std.meta.eql(old.flex, new.flex)) {
                p.dirty.layout = true;
            };
            for (w.children.items) |c| c.dirty.style = true;
            if (old.flex.container != new.flex.container or !std.meta.eql(old.flex.container_name, new.flex.container_name)) app.containerChanged(w);
            anim.keyframes(app, w, now);
        } else if (sheet and anim.transitionOf(app, w) != null) {
            // A transition runs to the new style: it ends at once.
            w.style = new;
            anim.cut(app, w);
            w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        } else if (sheet) {
            // The style of a part, such as `Entry::placeholder`, can
            // change with no change of the style of the widget.
            // A widget with its own `-font` can change its size when a
            // named font changes, as the title of a labelframe does.
            const font_own = if (@import("options.zig").maybe(w, "-font")) |sl| sl.set else false;
            w.invalidate(.{ .style = false, .measure = font_own, .layout = font_own, .paint = true });
        }
        if (below) for (w.children.items) |c| styleBelow(c);
        w.dirty.style = false;
        w.styled = true;
    }

    /// Marks a widget and all inside it. The paint too: the style of a
    /// part, such as `Entry::placeholder`, can change alone.
    fn styleBelow(w: *widget.Widget) void {
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        // No `style_pending`: this same walk of `restyle` comes to it.
        w.dirty.style = true;
        for (w.children.items) |c| styleBelow(c);
    }

    /// Computes the style of each widget that has the style flag. A
    /// change of the style marks the measure, layout, and paint flags of
    /// the widget and the style flag of its children.
    pub fn restyle(app: *App) void {
        app.style_pending = false;
        if (app.styles.generation != app.style_gen) app.markAllStyle();
        if (app.root) |r| app.restyleNode(r);
    }

    fn restyleNode(app: *App, w: *widget.Widget) void {
        if (w.dirty.style) app.computeOne(w);
        for (w.children.items) |c| app.restyleNode(c);
    }

    /// The widget that gets key events: the focus widget, or the toplevel.
    pub fn keyTarget(app: *App) ?*widget.Widget {
        // A posted drawn menu gets the keys, as the focus of Tk goes to a posted menu.
        if (app.menu_root) |m| if (m.alive()) return m;
        if (app.focus.current) |c| if (c.alive()) return c;
        return app.root;
    }

    /// Asks the backend for one `frame` event, unless one is pending.
    /// The data of a toplevel other than ".", or null.
    pub fn topOf(app: *App, w: *const Widget) ?*Top {
        _ = app;
        // A toplevel of the command `toplevel`, or a frame of `wm manage`.
        if (w.class == &@import("widgets/toplevel.zig").root_class or !w.isToplevel()) return null;
        return @ptrCast(@alignCast(w.data orelse return null));
    }

    /// The state of `wm` of MENU, made at its first use.
    fn menuWm(app: *App, menu: *const Widget) !*wm_mod.State {
        const gop = try app.menu_wm.getOrPut(app.gpa, @intFromPtr(menu));
        if (gop.found_existing) return gop.value_ptr.*;
        const st = app.gpa.create(wm_mod.State) catch |e| {
            _ = app.menu_wm.remove(@intFromPtr(menu));
            return e;
        };
        st.* = .{};
        gop.value_ptr.* = st;
        return st;
    }

    /// Frees the state of `wm` of a menu that is gone.
    pub fn forgetMenuWm(app: *App, menu: *const Widget) void {
        const kv = app.menu_wm.fetchRemove(@intFromPtr(menu)) orelse return;
        kv.value.deinit(app.gpa);
        app.gpa.destroy(kv.value);
    }

    /// The platform window of a toplevel.
    pub fn winOf(app: *App, top: *const Widget) ?*platform_mod.Window {
        if (app.topOf(top)) |t| return t.win;
        if (top == app.root) return app.window;
        return null;
    }

    pub fn renderOf(app: *App, top: *const Widget) *render_thread.RenderThread {
        if (app.topOf(top)) |t| return t.render;
        return app.render;
    }

    /// Puts the toplevel on top of the stacking order of the display, or
    /// at the bottom (`wm stackorder`).
    pub fn restack(app: *App, top: *const Widget, up: bool) void {
        const st = app.wmOf(top);
        app.hub.stack_count += 1;
        st.stack = if (up) app.hub.stack_count else -app.hub.stack_count;
        st.lowered = !up;
    }

    pub fn wmOf(app: *App, top: *const Widget) *wm_mod.State {
        if (app.topOf(top)) |t| return &t.wm;
        if (top.class == &@import("widgets/menu.zig").class) return app.menuWm(top) catch &app.wm;
        return &app.wm;
    }

    /// The toplevel of a platform window, or null.
    pub fn topOfWindow(app: *App, win: *const platform_mod.Window) ?*Widget {
        if (app.window == win) return app.root;
        for (app.tops.items) |t| if (app.topOf(t)) |d| {
            if (d.win == win) return t;
        };
        return null;
    }

    /// Asks the backend for one `frame` event for each window, unless one is pending.
    /// Marks the rows of radiobuttons for a check at the next frame.
    pub fn segmentsChanged(app: *App) void {
        if (app.segments_pending) return;
        app.segments_pending = true;
        app.requestFrame();
    }

    pub fn requestFrame(app: *App) void {
        if (!app.frame_requested) if (app.window) |win| {
            app.frame_requested = true;
            app.platform.requestFrame(win);
        };
        for (app.tops.items) |t| if (app.topOf(t)) |d| {
            if (!d.frame_requested) {
                d.frame_requested = true;
                app.platform.requestFrame(d.win);
            }
        };
    }

    pub fn frameError(app: *App, e: anyerror) void {
        var buf: [96]u8 = undefined;
        const msg = std.fmt.bufPrint(&buf, "ztk: frame failed: {s}\n", .{@errorName(e)}) catch return;
        app.writeError(msg);
    }

    /// Asks the backend for a window size, and takes the size at once when
    /// the backend gives it at once.
    pub fn setWindowSize(app: *App, requested: geom.Size) void {
        const root = app.root orelse return;
        app.setTopSize(root, requested);
    }

    /// Asks the backend for a size of the window of a toplevel, and takes the size at once when
    /// the backend gives it at once.
    pub fn setTopSize(app: *App, top: *Widget, requested: geom.Size) void {
        const win = app.winOf(top) orelse return;
        const size: geom.Size = .{ .w = std.math.clamp(requested.w, 1, max_window), .h = std.math.clamp(requested.h, 1, max_window) };
        app.platform.requestSize(win, size);
        if (win.size.w != top.geom.w or win.size.h != top.geom.h) {
            top.geom = .{ .x = 0, .y = 0, .w = win.size.w, .h = win.size.h };
            top.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
        }
    }

    /// Paints a widget and its children. The children are clipped to the
    /// box of the widget, as a window of Tk is. A focus outline or a shadow
    /// (`paint.overflow`) is drawn outside the box of its widget, so it has
    /// a clip of its own (`Builder.wide`): the box grown by the reach of
    /// the subtree of the child (`reach`), inside that clip of the widget
    /// itself. All else of the child stays in the box (ztk#2578). The outline of an entry flush
    /// with the edge of its frame shows on each side, also when that frame
    /// is flush with its own parent. A class whose children scroll with its
    /// content (`clips_children`) keeps each child inside its box.
    pub fn paintNode(app: *App, w: *widget.Widget, b: *scene_mod.Builder) anyerror!void {
        if (!w.mapped) return;
        const shown = anim.shown(app, w);
        const at = app.shownBox(w);
        w.painted = .{ .x = w.geom.x, .y = w.geom.y, .frame = app.paint_frame };
        if (w.slide != null) app.slides_painted = true;
        b.pushOffset(at.x, at.y);
        defer b.popOffset();
        // `rotate`, `scale`, and `transform` map the paint of the subtree.
        const dr = b.deviceRect(.{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h });
        const mapped = if (shown.transformMatrix(dr[0], dr[1], dr[2], dr[3], b.scale)) |m| blk: {
            b.pushTransform(m) catch break :blk false;
            break :blk true;
        } else false;
        defer if (mapped) b.popTransform();
        const outer = b.wide;
        const ov = paint.reach(w, &w.style);
        b.pushClip(.{ .x = -ov, .y = -ov, .w = w.geom.w + 2 * ov, .h = w.geom.h + 2 * ov });
        defer b.popClip();
        // A widget outside the clip draws no pixel, and its children are
        // inside it, so the paint skips it. A child that reaches out of
        // its parent (a shadow or a focus outline) gets a wider clip for it
        // below, so the check uses the reach of the subtree.
        if (b.wide[2] <= 0 or b.wide[3] <= 0) {
            if (reach(w) <= ov) return;
        }
        app.paint_count += 1;
        if (w.class.paint) |f| try app.paintOwn(w, b, f);
        // The image elements of a layout of the script on a ttk style.
        if (w.class.ttk) try @import("ttk/style.zig").paintElements(w, b);
        if (guest_mod.in(w)) |g| try guest_mod.paint(g, w, b);
        b.pushClip(.{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h });
        defer b.popClip();
        // A child toplevel has its own window and its own scene.
        // A flex container with `overflow` keeps its items strictly in its box.
        const strict = w.class.clips_children or flex_mod.clips(w);
        var rings: Rings = .{};
        defer rings.list.deinit(app.gpa);
        for (w.children.items, 0..) |c, i| if (!c.isToplevel()) {
            try app.raiseOutlines(w, b, outer, &rings, i);
            const cov = if (strict) 0 else reach(c);
            if (!strict) try app.noteOutline(w, &rings, i);
            if (cov == 0) {
                try app.paintNode(c, b);
                continue;
            }
            b.pushWide(outer, app.roomOf(w, c, cov));
            defer b.popClip();
            try app.paintNode(c, b);
        };
        try app.raiseOutlines(w, b, outer, &rings, w.children.items.len);
        if (w.class.overlay) |f| try f(w, b);
        if (w.container_data != null) try flex_mod.paintThumbs(w, b);
    }

    /// The box of a widget in its parent as this frame shows it: its
    /// geometry, moved by its slide to a new place and by `translate`.
    fn shownBox(app: *App, w: *widget.Widget) geom.Rect {
        // The time of the frame (`anim.tick`), so each widget moves by one time.
        const slid: [2]f32 = if (w.slide != null) layout.slideOffset(w, app.anim_last_us) else .{ 0, 0 };
        // `translate` of the shown style: a keyframe or a transition moves it.
        const tr = anim.shown(app, w).translate;
        return .{ .x = w.geom.x + num.pxRound(slid[0] + tr[0]), .y = w.geom.y + num.pxRound(slid[1] + tr[1]), .w = w.geom.w, .h = w.geom.h };
    }

    /// The box of `shownBox` after `rotate`, `scale`, and `transform`: x0,
    /// y0, x1, y1 of the box around it.
    fn drawnBox(app: *App, w: *widget.Widget) [4]f32 {
        const s = app.shownBox(w);
        const x: f32 = @floatFromInt(s.x);
        const y: f32 = @floatFromInt(s.y);
        const wd: f32 = @floatFromInt(s.w);
        const ht: f32 = @floatFromInt(s.h);
        const m = anim.shown(app, w).transformMatrix(x, y, wd, ht, 1) orelse return .{ x, y, x + wd, y + ht };
        const p0 = scene_mod.Xform.apply(m, x, y);
        var r: [4]f32 = .{ p0[0], p0[1], p0[0], p0[1] };
        for ([3][2]f32{ .{ x + wd, y }, .{ x + wd, y + ht }, .{ x, y + ht } }) |c| {
            const p = scene_mod.Xform.apply(m, c[0], c[1]);
            r = .{ @min(r[0], p[0]), @min(r[1], p[1]), @max(r[2], p[0]), @max(r[3], p[1]) };
        }
        return r;
    }

    /// The room of the shadows and the outlines of the child `c` in `w`:
    /// the box of `w`, grown by `out`. At an edge that the child itself
    /// goes past, the box ends the child, and its shadow and outline end
    /// there too: the shadow lies under the whole child, so it would show
    /// there in place of the child (ztk#2578).
    fn roomOf(app: *App, w: *const widget.Widget, c: *widget.Widget, out: i32) geom.Rect {
        const at = app.drawnBox(c);
        // Less than this past an edge is the rounding of the map.
        const eps = 0.01;
        const l = if (at[0] < -eps) 0 else out;
        const t = if (at[1] < -eps) 0 else out;
        const r = if (at[2] > @as(f32, @floatFromInt(w.geom.w)) + eps) 0 else out;
        const b = if (at[3] > @as(f32, @floatFromInt(w.geom.h)) + eps) 0 else out;
        return .{ .x = -l, .y = -t, .w = w.geom.w + l + r, .h = w.geom.h + t + b };
    }

    /// The outlines that `raiseOutlines` paints again.
    const Rings = struct {
        const Ring = struct { child: usize, before: usize };
        list: std.ArrayListUnmanaged(Ring) = .empty,
        /// The least `before` of the list that is still to come.
        next: usize = std.math.maxInt(usize),
    };

    /// The focus outline of a child goes outside its box, and a sibling
    /// painted after the child can cover it: the label of a grid row
    /// flush with its entry (ztk#737). The outline of such a child is
    /// painted again after these neighbors, but before the first sibling
    /// that lies above the child, such as an open panel (ztk#2571).
    fn noteOutline(app: *App, w: *widget.Widget, rings: *Rings, i: usize) !void {
        const kids = w.children.items;
        const c = kids[i];
        if (!c.mapped) return;
        const s = anim.shown(app, c);
        if (!paint.hasOutline(s)) return;
        const ov = paint.overflow(s);
        const ring: geom.Rect = .{ .x = c.geom.x - ov, .y = c.geom.y - ov, .w = c.geom.w + 2 * ov, .h = c.geom.h + 2 * ov };
        var covered = false;
        const before = for (kids[i + 1 ..], i + 1..) |n, k| {
            if (!n.mapped or n.isToplevel() or ring.intersect(n.geom).isEmpty()) continue;
            if (liesAbove(n, c)) break k;
            covered = true;
        } else kids.len;
        if (!covered) return;
        try rings.list.append(app.gpa, .{ .child = i, .before = before });
        rings.next = @min(rings.next, before);
    }

    /// True when the later sibling `n` lies on `c`, and is no neighbor of
    /// it: it covers a part of the box, or `place` puts it over the
    /// widgets of another manager.
    fn liesAbove(n: *const widget.Widget, c: *const widget.Widget) bool {
        if (!c.geom.intersect(n.geom).isEmpty()) return true;
        const place = &@import("place.zig").manager;
        return n.manager == place and c.manager != place;
    }

    /// Paints the outlines of `rings` that come before the child `at`.
    fn raiseOutlines(app: *App, w: *widget.Widget, b: *scene_mod.Builder, outer: [4]f32, rings: *Rings, at: usize) !void {
        if (rings.next != at) return;
        rings.next = std.math.maxInt(usize);
        for (rings.list.items) |r| {
            if (r.before > at) rings.next = @min(rings.next, r.before);
            if (r.before != at) continue;
            const c = w.children.items[r.child];
            const s = anim.shown(app, c);
            const ov = paint.overflow(s);
            b.pushWide(outer, app.roomOf(w, c, ov));
            defer b.popClip();
            const box = app.shownBox(c);
            b.pushOffset(box.x, box.y);
            defer b.popOffset();
            try paint.outline(c, b, s);
        }
    }

    /// How far the focus outline or the shadow of a widget or of one of its
    /// descendants can reach out of the box of the widget, in logical
    /// pixels. A descendant inside a class with `clips_children` stays in
    /// its box.
    fn reach(w: *widget.Widget) i32 {
        if (!w.mapped) return 0;
        var r = paint.reach(w, &w.style);
        if (w.class.clips_children) return r;
        for (w.children.items) |c| if (!c.isToplevel()) {
            r = @max(r, reach(c));
        };
        return r;
    }

    /// Paints the quads of one widget. A widget with an animation of its
    /// paint (a transition, a keyframe animation, a color of `ztk::animate`,
    /// or the move of a part) is painted for each stop of the animation,
    /// and the frame gets each list of quads, so the render thread can
    /// move the quads for the time that it draws. When the lists differ in
    /// their count, the widget is painted once for the time of the frame.
    fn paintOwn(app: *App, w: *widget.Widget, b: *scene_mod.Builder, f: PaintFn) anyerror!void {
        if (app.anim_frame == null) return f(w, b);
        const now = app.anim_frame.?.time_us;
        if (anim.keyOf(app, w)) |k| {
            // A move of `translate` moves the children too, so the script
            // paints each frame at the shown offset (`paintNode`).
            if (!k.done and k.offsets.len >= 2 and !anim.keyMovesTranslate(k, &w.style)) {
                const sp = k.spec.spec;
                const delay = @as(i64, sp.delay_ms) * 1000;
                const tmpl: scene_mod.FrameAnim = .{
                    .first = 0,
                    .count = 0,
                    .from = 0,
                    .start_us = k.start_us,
                    .delay_us = delay,
                    .len_us = @max(sp.totalUs() - delay, 1),
                    .timing = sp.timing,
                    .iterations = k.spec.count,
                    .direction = @fromBackingInt(@intCast(@backingInt(k.spec.direction))),
                    .fill_backwards = k.spec.fill == .backwards or k.spec.fill == .both,
                    .fill_forwards = k.spec.fill == .forwards or k.spec.fill == .both,
                    .base = true,
                };
                // The stops, then the computed style for the base set.
                const Stops = struct {
                    k: *const anim.KeyAnim,
                    w: *widget.Widget,
                    fn set(a: *App, ctx: *const anyopaque, i: ?usize) void {
                        const c: *const @This() = @ptrCast(@alignCast(ctx));
                        const idx = i orelse {
                            a.paint_override = null;
                            return;
                        };
                        a.paint_override = .{ .widget = c.w, .style = if (idx < c.k.stops.len) &c.k.stops[idx] else &c.w.style };
                    }
                };
                const ctx: Stops = .{ .k = k, .w = w };
                if (try app.paintStops(w, b, f, k.stops.len + 1, .{ .ctx = &ctx, .set = Stops.set }, k.offsets, tmpl)) return;
                return f(w, b);
            }
        }
        if (anim.transitionOf(app, w)) |a| {
            if (a.layout or anim.otherPlace(&a.from, &a.to)) return f(w, b);
            // One timing moves all quads: the property with the longest time.
            var spec: style_mod.TransSpec = .{};
            for (a.spec.props) |p| if (p.active() and p.totalUs() > spec.totalUs()) {
                spec = p;
            };
            const delay = @as(i64, spec.delay_ms) * 1000;
            const tmpl: scene_mod.FrameAnim = .{ .first = 0, .count = 0, .from = 0, .start_us = a.start_us, .delay_us = delay, .len_us = spec.totalUs() - delay, .timing = spec.timing };
            const Two = struct {
                a: *const anim.Anim,
                w: *widget.Widget,
                fn set(ap: *App, ctx: *const anyopaque, i: ?usize) void {
                    const c: *const @This() = @ptrCast(@alignCast(ctx));
                    const idx = i orelse {
                        ap.paint_override = null;
                        return;
                    };
                    ap.paint_override = .{ .widget = c.w, .style = if (idx == 0) &c.a.from else &c.a.to };
                }
            };
            const ctx: Two = .{ .a = a, .w = w };
            if (try app.paintStops(w, b, f, 2, .{ .ctx = &ctx, .set = Two.set }, &.{ 0, 1 }, tmpl)) return;
            return f(w, b);
        }
        if (animate_mod.paintMove(app, w, now)) |m| {
            // The quads move with the progress, so the paint now and the paint at the end
            // give each other time, by a line through both.
            const End = struct {
                style: style_mod.Style,
                w: *widget.Widget,
                fn set(ap: *App, ctx: *const anyopaque, i: ?usize) void {
                    const c: *const @This() = @ptrCast(@alignCast(ctx));
                    ap.paint_override = if (i != null and i.? == 1) .{ .widget = c.w, .style = &c.style } else null;
                }
            };
            const ctx: End = .{ .style = m.end, .w = w };
            if (try app.paintStops(w, b, f, 2, .{ .ctx = &ctx, .set = End.set }, &.{ m.now, 1 }, m.anim)) return;
            return f(w, b);
        }
        // The move of a part: paint once, and when one part moves, paint its end too.
        const first = b.scene.quads.items.len;
        app.part_move = .none;
        if (app.record != .off and w.class.record) try app.paintRecorded(w, b, f) else try f(w, b);
        const pm = app.part_move;
        app.part_move = .none;
        if (pm != .one) return;
        const m = pm.one;
        if (@abs(1 - m.now) < 1e-3) return;
        app.part_move = .blocked;
        defer app.part_move = .none;
        // The paint now again, and the paint at the end.
        const Phase = struct {
            fn set(ap: *App, _: *const anyopaque, i: ?usize) void {
                ap.part_end = i != null and i.? == 1;
            }
        };
        b.scene.quads.shrinkRetainingCapacity(first);
        const ok = try app.paintStops(w, b, f, 2, .{ .ctx = app, .set = Phase.set }, &.{ m.now, 1 }, m.anim);
        if (!ok) try f(w, b);
    }

    /// The paint of a widget with no animation through its picture: a
    /// replay while its key is the same, else a paint that records a new
    /// picture. A recording that a replay cannot make, or a paint that
    /// moves a part, keeps no picture.
    fn paintRecorded(app: *App, w: *widget.Widget, b: *scene_mod.Builder, f: PaintFn) !void {
        const o = b.origin();
        const key: record_mod.Key = .{
            .serial = w.paint_serial,
            .width = w.geom.w,
            .height = w.geom.h,
            .scale = b.scale,
            .styles = app.styles.generation,
            .epoch = app.atlas.epoch(),
            .images = app.images.generation,
            .clip = .{ b.clip[0] - o[0], b.clip[1] - o[1], b.clip[2], b.clip[3] },
            .wide = .{ b.wide[0] - o[0], b.wide[1] - o[1], b.wide[2], b.wide[3] },
            .cull = b.cull,
            .class = if (w.class.paint_key) |k| k(w) else 0,
        };
        const pic = w.picture orelse blk: {
            const p = try app.gpa.create(record_mod.WidgetPicture);
            p.* = .{};
            w.picture = p;
            break :blk p;
        };
        if (pic.key) |k| if (k.eql(key)) {
            app.record_replays += 1;
            if (app.record == .check) return app.checkReplay(w, b, f, pic, key);
            return pic.rec.replay(b, app.atlas, &app.record_scratch);
        };
        return app.recordPaint(w, b, f, pic, key);
    }

    fn recordPaint(app: *App, w: *widget.Widget, b: *scene_mod.Builder, f: PaintFn, pic: *record_mod.WidgetPicture, key: record_mod.Key) !void {
        pic.rec.clear();
        pic.key = null;
        const saved = b.record;
        b.record = &pic.rec;
        defer b.record = saved;
        // A paint that asks for the next frame reads the clock (a spring,
        // a spinner, a move): it keeps no picture.
        const more = app.anim_more;
        app.anim_more = false;
        defer app.anim_more = app.anim_more or more;
        // So does a paint that gives a motion to the render thread, as a
        // running progress bar: a replay draws the quads with no motion
        // (ztk#2576).
        const anims = if (app.anim_frame) |fr| fr.anims.items.len else 0;
        try f(w, b);
        const moves = if (app.anim_frame) |fr| fr.anims.items.len != anims else false;
        // A drag of the frame does not replay: a paint while a thumb
        // drags the view keeps no picture.
        const dragged = if (app.scroll_link) |l| l.target == w else false;
        if (!pic.rec.broken and app.part_move == .none and !app.anim_more and !moves and !dragged) pic.key = key;
    }

    /// `ZTK_RECORD_CHECK=1`: the replay, then a paint in its place, and a
    /// note on stderr when they differ. The paint stays in the scene.
    fn checkReplay(app: *App, w: *widget.Widget, b: *scene_mod.Builder, f: PaintFn, pic: *record_mod.WidgetPicture, key: record_mod.Key) !void {
        const s = b.scene;
        const q0 = s.quads.items.len;
        const p0 = s.mesh_pts.items.len;
        const n0 = s.mesh_idx.items.len;
        const d0 = s.backdrops.items.len;
        try pic.rec.replay(b, app.atlas, &app.record_scratch);
        const quads = try app.gpa.dupe(scene_mod.Quad, s.quads.items[q0..]);
        defer app.gpa.free(quads);
        const pts = try app.gpa.dupe([6]f32, s.mesh_pts.items[p0..]);
        defer app.gpa.free(pts);
        const idx = try app.gpa.dupe(u32, s.mesh_idx.items[n0..]);
        defer app.gpa.free(idx);
        s.quads.shrinkRetainingCapacity(q0);
        s.mesh_pts.shrinkRetainingCapacity(p0);
        s.mesh_idx.shrinkRetainingCapacity(n0);
        s.backdrops.shrinkRetainingCapacity(d0);
        try app.recordPaint(w, b, f, pic, key);
        const painted = s.quads.items[q0..];
        const same_quads = std.mem.eql(u8, std.mem.sliceAsBytes(quads), std.mem.sliceAsBytes(painted));
        if (same_quads and std.mem.eql(u8, std.mem.sliceAsBytes(pts), std.mem.sliceAsBytes(s.mesh_pts.items[p0..])) and std.mem.eql(u32, idx, s.mesh_idx.items[n0..])) return;
        app.record_mismatches += 1;
        // The web build and an image with no operating system have no
        // stderr: they count the mismatch only.
        if (comptime (@import("builtin").cpu.arch.isWasm() or @import("builtin").os.tag == .freestanding)) return;
        var at: usize = 0;
        while (at < @min(quads.len, painted.len) and std.mem.eql(u8, std.mem.asBytes(&quads[at]), std.mem.asBytes(&painted[at]))) at += 1;
        std.debug.print("ztk: record check: {s} ({s}): the replay differs from the paint at quad {d} ({d} replayed, {d} painted)\n", .{ w.path, w.class.command, at, quads.len, painted.len });
        if (at < quads.len and at < painted.len) std.debug.print("  replayed {any}\n  painted  {any}\n", .{ quads[at], painted[at] });
        // A test with the check on fails at the frame, with its name.
        if (@import("builtin").is_test) return error.RecordMismatch;
    }

    pub const PaintFn = *const fn (w: *widget.Widget, b: *scene_mod.Builder) anyerror!void;

    pub const Stage = struct {
        ctx: *const anyopaque,
        /// Sets the state of the paint of set i, or puts the state back for null.
        set: *const fn (app: *App, ctx: *const anyopaque, i: ?usize) void,
    };

    /// Paints a widget once for each set of an animation, and adds the
    /// lists and the animation to the frame. The last set stays in the
    /// scene. `tmpl` gives the timing. Returns false, with no quad added,
    /// when the sets differ in their count of quads.
    fn paintStops(app: *App, w: *widget.Widget, b: *scene_mod.Builder, f: PaintFn, sets: usize, stage: Stage, offsets: []const f32, tmpl: scene_mod.FrameAnim) !bool {
        const fr = app.anim_frame.?;
        const quads = &b.scene.quads;
        const first = quads.items.len;
        const mark = fr.anim_quads.items.len;
        const dmark = fr.drags.items.len;
        const rmark = fr.drag_rects.items.len;
        defer stage.set(app, stage.ctx, null);
        // Each set keeps the quads outside the clip, so quad k is the same
        // glyph in each set. With the culling, text that moves under its
        // clip, such as the text of a scrolled entry, kept other glyphs in
        // each set with the same count, and the animation drew the glyph
        // images of one set at the places of another.
        const cull = b.cull;
        b.cull = false;
        defer b.cull = cull;
        var count: ?usize = null;
        var k: usize = 0;
        while (k < sets) : (k += 1) {
            stage.set(app, stage.ctx, k);
            // Only the drags of the last paint stay.
            fr.drags.shrinkRetainingCapacity(dmark);
            fr.drag_rects.shrinkRetainingCapacity(rmark);
            try f(w, b);
            const n = quads.items.len - first;
            if (count == null) count = n;
            if (n != count.? or n == 0) {
                fr.anim_quads.shrinkRetainingCapacity(mark);
                fr.drags.shrinkRetainingCapacity(dmark);
                fr.drag_rects.shrinkRetainingCapacity(rmark);
                quads.shrinkRetainingCapacity(first);
                return false;
            }
            try fr.anim_quads.appendSlice(b.gpa, quads.items[first..]);
            if (k + 1 < sets) quads.shrinkRetainingCapacity(first);
        }
        const off_at = fr.anim_offsets.items.len;
        try fr.anim_offsets.appendSlice(b.gpa, offsets);
        var a = tmpl;
        a.first = @intCast(first);
        a.count = @intCast(count.?);
        a.from = @intCast(mark);
        a.stops = @intCast(offsets.len);
        a.offsets = @intCast(off_at);
        try fr.anims.append(b.gpa, a);
        return true;
    }

    /// Adds a drag of the quads from `first` to the end of the scene to the
    /// frame, so the render thread moves them with the pointer. `base`,
    /// `lo`, and `hi` are logical pixels of the window. See `scene.FrameDrag`.
    pub fn addDrag(app: *App, b: *scene_mod.Builder, first: usize, axis: u1, stretch: bool, base: f32, lo: f32, hi: f32) !void {
        return app.addDragGain(b, first, axis, stretch, base, lo, hi, 1);
    }

    /// `addDrag` with a gain: the quads move by `gain` times the distance of the pointer.
    pub fn addDragGain(app: *App, b: *scene_mod.Builder, first: usize, axis: u1, stretch: bool, base: f32, lo: f32, hi: f32, gain: f32) !void {
        const fr = app.anim_frame orelse return;
        const quads = b.scene.quads.items;
        if (first >= quads.len) return;
        const at = fr.drag_rects.items.len;
        for (quads[first..]) |q| try fr.drag_rects.append(b.gpa, q.rect);
        try fr.drags.append(b.gpa, .{ .first = @intCast(first), .count = @intCast(quads.len - first), .rects = @intCast(at), .axis = axis, .stretch = stretch, .base = base, .lo = lo, .hi = hi, .scale = b.scale, .gain = gain });
    }

    /// Notes the move of a part in the paint of a widget, for `paintOwn`.
    pub fn notePartMove(app: *App, start_us: i64, spec: style_mod.TransSpec, now_p: f32) void {
        const delay = @as(i64, spec.delay_ms) * 1000;
        const a: scene_mod.FrameAnim = .{ .first = 0, .count = 0, .from = 0, .start_us = start_us, .delay_us = delay, .len_us = @max(spec.totalUs() - delay, 1), .timing = spec.timing };
        switch (app.part_move) {
            .none => app.part_move = .{ .one = .{ .anim = a, .now = now_p } },
            .one => |o| if (o.anim.start_us != a.start_us or o.anim.len_us != a.len_us or o.anim.delay_us != a.delay_us or !std.meta.eql(o.anim.timing, a.timing)) {
                app.part_move = .mixed;
            },
            .mixed, .blocked => {},
        }
    }

    /// True when `w` goes off the screen because the program hid it. A window
    /// of a text or a canvas that scrolls out of the view was there all the
    /// time for the reader, and so was the content of a window that comes
    /// back from an icon.
    fn programHid(_: *App, w: *widget.Widget) bool {
        if (w.isToplevel()) return false;
        const m = w.manager orelse return true;
        return !std.mem.eql(u8, m.name, "text") and !std.mem.eql(u8, m.name, "canvas");
    }

    /// A widget that the program hid shows again: it goes from the style of
    /// `@starting-style` to its style once more, as a new widget does (ztk#836).
    fn startAgain(app: *App, w: *widget.Widget) void {
        if (!app.styles.has_starting or !w.styled) return;
        const to = anim.target(app, w).*;
        if (!to.transition.any()) return;
        const parent_style: ?*const style_mod.Style = if (w.parent) |p| &p.style else null;
        var env = app.env;
        env.starting = true;
        const first = app.styles.compute(w, null, parent_style, env);
        // `compute` keeps the variables of the widget: the true style
        // puts its own back.
        _ = app.styles.compute(w, null, parent_style, app.env);
        if (first.eql(&to)) return;
        anim.start(app, w, &first, &to, app.platform.nowUs()) catch return;
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    }

    /// Delivers Map, Unmap, and Configure events for each widget whose
    /// mapped flag or geometry changed since the last report.
    pub fn reportGeometry(app: *App, w: *widget.Widget) void {
        app.reportGeometryIn(w, false, false);
    }

    /// `hold`: the toplevel of `w` maps in `update idletasks`. The window
    /// system reports the map of a toplevel as an event, so its Map and
    /// Visibility events, and those of its widgets, wait for the event
    /// loop (`hold_maps`). `off`: the toplevel or a container of `w` is off
    /// the screen, so `w` is not mapped.
    fn reportGeometryIn(app: *App, w: *widget.Widget, held: bool, off: bool) void {
        if (!w.alive()) return;
        // A withdrawn or iconic toplevel is off the screen: it gets Unmap,
        // and Map when it comes back.
        const mapped = app.onScreen(w, off);
        // Only the first map of a toplevel waits: a window that comes back
        // from an icon maps in `update idletasks`.
        const hold = held or (app.hold_maps and w.isToplevel() and mapped and !w.cfg_mapped and !app.wmOf(w).mapped_once);
        // The toplevel is on the screen after this idle update, also while
        // its Map event waits (`winfo ismapped`).
        if (w.isToplevel() and mapped) app.wmOf(w).map_seen = true;
        if (w.isToplevel() and mapped) @import("testcmds.zig").mapped(w);
        if (w.isToplevel()) app.wmOf(w).geom_seen = true;
        if (w.isToplevel() and mapped and !hold) app.wmOf(w).mapped_once = true;
        if (hold and mapped and !w.cfg_mapped) {
            app.maps_held = true;
        } else if (mapped != w.cfg_mapped) {
            // The flag changes before an event goes out, as in Tk: a
            // binding of the content that maps `w` again and runs `update`
            // gets the Map event of `w` there, before its Unmap event
            // (ztk#2514).
            w.cfg_mapped = mapped;
            if (!mapped) {
                w.starts_again = if (off) w.parent.?.starts_again else app.programHid(w);
                // The content gets Unmap first, as in Tk.
                app.reportContent(w, false, true);
                if (!w.alive()) return;
                if (!w.cfg_mapped) @import("widgets/textdebug.zig").windowGone(w);
            }
            if (mapped and w.starts_again) {
                w.starts_again = false;
                app.startAgain(w);
            }
            var ev: bind.WidgetEvent = .{ .type = if (mapped) .map else .unmap, .widget = w };
            bind.deliver(app, &ev);
            if (!w.alive()) return;
            // A binding put `w` back on the screen: it gets its Map event
            // too, and then its content. An `update` of the binding can
            // have reported them already.
            if (!mapped and (app.onScreen(w, off) or shows(app, w))) {
                if (!w.cfg_mapped) {
                    w.cfg_mapped = true;
                    var back: bind.WidgetEvent = .{ .type = .map, .widget = w };
                    bind.deliver(app, &back);
                }
                if (w.alive()) app.reportContent(w, held, false);
                return;
            }
            // The binding took `w` off the screen: it gets Unmap now, and
            // its content does not map.
            if (mapped and !app.onScreen(w, off)) return app.reportGeometryIn(w, held, off);
            // A window that maps becomes visible, as X11 reports it.
            if (mapped and w.alive()) {
                var vis: bind.WidgetEvent = .{ .type = .visibility, .widget = w };
                bind.deliver(app, &vis);
            }
        }
        if (!w.alive()) return;
        if (mapped and @import("widgets/text.zig").isText(w)) @import("widgets/text.zig").viewData(w).shown_serial = w.content_serial;
        const g = w.geom;
        const c = w.cfg_geom;
        // A toplevel that moves on the screen gets Configure too, as the
        // window system reports the move.
        var moved = false;
        if (w.isToplevel() and w.mapped) {
            const st = app.wmOf(w);
            const o = wm_mod.screenOrigin(app, w, false);
            if (st.cfg_pos) |old| moved = old.x != o.x or old.y != o.y;
            st.cfg_pos = o;
        }
        if (moved or g.x != c.x or g.y != c.y or g.w != c.w or g.h != c.h) {
            w.cfg_geom = g;
            const at: geom.Point = if (w.isToplevel()) wm_mod.placeOnScreen(app, w) else .{ .x = g.x, .y = g.y };
            var ev: bind.WidgetEvent = .{ .type = .configure, .widget = w, .x = at.x, .y = at.y, .width = g.w, .height = g.h };
            bind.deliver(app, &ev);
        }
        app.reportContent(w, hold, !mapped);
    }

    /// True when `w` is mapped, with `off` as in `reportGeometryIn`. A
    /// window embedded in its text stays mapped while the text is off the
    /// screen, until the text changes, as in Tk.
    fn onScreen(app: *App, w: *widget.Widget, off: bool) bool {
        if (!w.mapped) return false;
        if (w.isToplevel()) return !(app.wmOf(w).withdrawn or wm_mod.iconicNow(app, w));
        return !off or (w.cfg_mapped and @import("widgets/textembed.zig").keepsMapped(w));
    }

    /// True when `w` and each container of it are mapped and the toplevel
    /// is on the screen.
    fn shows(app: *App, w: *widget.Widget) bool {
        var x = w;
        while (!x.isToplevel()) x = if (x.mapped) x.parent orelse return true else return false;
        return app.onScreen(x, false);
    }

    /// `reportGeometryIn` for each child of `w`.
    fn reportContent(app: *App, w: *widget.Widget, held: bool, off: bool) void {
        var i: usize = 0;
        while (i < w.children.items.len) : (i += 1) app.reportGeometryIn(w.children.items[i], held, off);
    }

    fn colorF(c: geom.Color) [4]f32 {
        return .{
            @as(f32, @floatFromInt(c.r)) / 255,
            @as(f32, @floatFromInt(c.g)) / 255,
            @as(f32, @floatFromInt(c.b)) / 255,
            @as(f32, @floatFromInt(c.a)) / 255,
        };
    }

    /// On a phone the app draws under the status bar and the navigation
    /// bar, so their icons follow the background of the window: light
    /// icons over a dark background (a relative luminance under 0.5), and
    /// dark icons over a light one. The backend hears of each change.
    fn barsFollow(app: *App, top: *widget.Widget, win: *platform_mod.Window, wms: anytype) void {
        const c = top.style.background;
        if (c.a == 0) return;
        const lum = (0.2126 * @as(f32, @floatFromInt(c.r)) + 0.7152 * @as(f32, @floatFromInt(c.g)) + 0.0722 * @as(f32, @floatFromInt(c.b))) / 255;
        const dark = lum < 0.5;
        if (wms.bars_dark == dark) return;
        wms.bars_dark = dark;
        app.platform.setWindowDark(win, dark);
    }

    /// Runs the stages that the dirty flags ask for, for one toplevel:
    /// style, measure and layout, the window size, paint, and draw. It
    /// returns true when it drew. With no dirty flag it does nothing.
    /// A toplevel with no `wm geometry` gets the size that its content
    /// requests, within its `wm minsize` and `wm maxsize`, after a layout.
    /// A size of `wm geometry`, or the size of a toplevel that does not
    /// propagate, goes into the limits too, as in Tk.
    fn fitTop(app: *App, top: *widget.Widget, wms: anytype) void {
        if (@import("embed.zig").fit(app, top)) return;
        const lim = wm_mod.sizeLimits(app, top);
        if (wms.geometry) |g| {
            const c = wm_mod.clampSize(g, lim);
            if (c.w == g.w and c.h == g.h) return;
            wms.geometry = c;
            @import("titlebar.zig").setGeometry(app, top);
            _ = layout.run(top);
            return;
        }
        // A toplevel with no content and a request above 1 in one direction
        // gets that size, as in Tk, with 1 for the other direction. So does
        // one whose content does not propagate, when it has a `-width` or a
        // `-height` of its own.
        const own = if (layout.hasContent(top)) ownSize(top) else top.req.w > 1 or top.req.h > 1;
        if (!layout.propagates(top) and !own) {
            if (app.winOf(top) == null or top.geom.w <= 0) return;
            // A new size of -width or -height sets the window size, as in Tk
            // (Tk_GeometryRequest from ConfigureToplevel in tkWindow.c). A
            // change of the request by the content or by `pack propagate` does
            // not, and a size that the user set stays.
            const opt = optionSize(top);
            if (opt.w != wms.last_opt.w or opt.h != wms.last_opt.h) {
                wms.last_opt = opt;
                if (opt.w > 0 and opt.h > 0) {
                    app.setTopSize(top, wm_mod.clampSize(opt, lim));
                    // The limits follow the new size: a fixed window sends
                    // the new size, not the old one.
                    if (app.winOf(top)) |win| app.syncMinSize(top, wms, win);
                    _ = layout.run(top);
                    return;
                }
            }
            const bar = @import("titlebar.zig").height(top);
            const cur: geom.Size = .{ .w = top.geom.w, .h = top.geom.h - bar };
            const c = wm_mod.clampSize(cur, lim);
            if (c.w == cur.w and c.h == cur.h) return;
            app.setTopSize(top, .{ .w = c.w, .h = c.h +| bar });
            _ = layout.run(top);
            return;
        }
        wms.last_opt = optionSize(top);
        const want = wm_mod.clampSize(top.req, lim);
        if (want.w == wms.last_req.w and want.h == wms.last_req.h) return;
        wms.last_req = want;
        app.setTopSize(top, want);
        _ = layout.run(top);
    }

    /// True when a toplevel has a `-width` or a `-height` above 0.
    fn ownSize(top: *const widget.Widget) bool {
        inline for (.{ "-width", "-height" }) |name| {
            const v = @import("options.zig").get(top, name).value;
            if (v == .pixels and v.pixels > 0) return true;
        }
        return false;
    }

    /// The size that the options -width and -height of a toplevel give.
    /// The options are read directly: the measure of a frame or a
    /// toplevel gives its old request for a size of 0 by 0, and that
    /// request is not an option size.
    fn optionSize(top: *widget.Widget) geom.Size {
        const options = @import("options.zig");
        const ws = options.maybe(top, "-width") orelse {
            const f = top.class.measure orelse return .{};
            return f(top);
        };
        const hs = options.maybe(top, "-height") orelse return .{};
        return .{
            .w = if (ws.value == .pixels) ws.value.pixels else 0,
            .h = if (hs.value == .pixels) hs.value.pixels else 0,
        };
    }

    /// The least size of a toplevel: the size of `wm minsize`, or, with no
    /// `wm minsize`, the size that its content requests, so that a user
    /// who makes the window smaller does not cut the content off. A
    /// toplevel whose geometry does not propagate (`pack propagate . 0`)
    /// keeps the least size of Tk, 1x1. The backend gets the size when it
    /// changes, also a size of `wm minsize` from before the window.
    /// The largest size goes too: the size of `wm maxsize`, or none. The
    /// sizes of the script get the height of the drawn title bar, and a
    /// window that is not resizable keeps its size (`titlebar.frameLimits`)
    /// on a backend with `setMaxSize`.
    fn syncMinSize(app: *App, top: *widget.Widget, wms: anytype, win: *platform_mod.Window) void {
        if (win.guest != null) return;
        const lim = wm_mod.sizeLimits(app, top);
        const want: geom.Size = if (wms.minsize_set) wms.minsize else if (layout.propagates(top)) .{
            .w = std.math.clamp(top.req.w, 1, lim[1].w),
            .h = std.math.clamp(top.req.h, 1, lim[1].h),
        } else .{ .w = 1, .h = 1 };
        const f = titlebar.frameLimits(.{
            .min = want,
            .min_from_script = wms.minsize_set,
            .max = if (wms.maxsize_set) lim[1] else null,
            // Win32 and X11 keep a least size that clamps a later shrink, so
            // a fixed size goes only to a backend with a largest size.
            .resizable = if (app.platform.vtable.setMaxSize != null) wms.resizable else .{ true, true },
            .current = .{ .w = top.geom.w, .h = top.geom.h },
            .bar = titlebar.height(top),
        });
        if (app.platform.vtable.setMaxSize) |set| {
            const same = if (wms.max_sent) |old| old.w == f.max.w and old.h == f.max.h else false;
            if (!same) {
                wms.max_sent = f.max;
                set(app.platform.ptr, win, f.max);
            }
        }
        if (wms.min_sent) |old| if (old.w == f.min.w and old.h == f.min.h) return;
        wms.min_sent = f.min;
        app.platform.vtable.setMinSize(app.platform.ptr, win, f.min);
    }

    /// Restyles a toplevel when its width or its height crossed a limit of
    /// a media query, such as `min-width` or `max-height`. The restyle marks the measure flags,
    /// so the relayout loop of `frame` lays the window out again.
    fn mediaCheck(app: *App, top: *widget.Widget, wms: anytype) void {
        if (app.styles.size_conds.items.len == 0) return;
        const sig = app.styles.sizeSignature(.{ @floatFromInt(@max(top.geom.w, 0)), @floatFromInt(@max(top.geom.h, 0)) });
        if (wms.media_sig) |old| if (old == sig) return;
        wms.media_sig = sig;
        app.styles.size_gen +%= 1;
        markStyleTree(top, true);
        app.restyle();
    }

    /// The most passes of `containerCheck`.
    const max_container_passes = 8;

    /// Restyles the widgets of each container of `top` whose size crossed
    /// a limit of an `@container` rule, and lays the window out again.
    /// With no such rule or no container it does nothing.
    ///
    /// The width that a query asks about does not depend on the content
    /// of its container (`layout.contain`), so a query of a container
    /// settles in one pass, and nested containers need one pass for each
    /// level. A layout around the container can still make a loop, as a
    /// column that wraps by the height of the container does. The count
    /// of passes ends it at the layout of the last pass.
    fn containerCheck(app: *App, top: *widget.Widget, wms: anytype) void {
        if (app.styles.container_conds.items.len == 0 or app.styles.queries.count() == 0) return;
        var n: u8 = 0;
        while (n < max_container_passes) : (n += 1) {
            var changed = false;
            var it = app.styles.queries.iterator();
            while (it.next()) |e| {
                const w = e.key_ptr.*;
                if (w.toplevel() != top) continue;
                app.container_checks += 1;
                const sig = app.styles.containerSignature(w);
                if (e.value_ptr.*) |old| if (old == sig) continue;
                // The first size of a container starts no transition.
                if (e.value_ptr.* == null) cutStyleTree(w);
                e.value_ptr.* = sig;
                for (w.children.items) |c| if (!c.isToplevel()) markStyleTree(c, false);
                changed = true;
            }
            if (!changed) return;
            app.styles.size_gen +%= 1;
            app.restyle();
            _ = layout.run(top);
            app.fitTop(top, wms);
        }
    }

    /// The styles below a container change at once at the next restyle.
    fn cutStyleTree(w: *widget.Widget) void {
        for (w.children.items) |c| if (!c.isToplevel()) {
            c.dirty.sheet = true;
            cutStyleTree(c);
        };
    }

    /// Follows a change of `container-type` or `container-name` of `w`:
    /// the widgets below it can have another container.
    fn containerChanged(app: *App, w: *widget.Widget) void {
        if (w.style.flex.container == .normal) {
            _ = app.styles.queries.remove(w);
        } else app.styles.queries.put(app.gpa, w, null) catch {};
        if (app.styles.container_conds.items.len > 0) {
            for (w.children.items) |c| if (!c.isToplevel()) markStyleTree(c, false);
        }
    }

    fn markStyleTree(w: *widget.Widget, root: bool) void {
        // Another toplevel has its own size.
        if (!root and w.isToplevel()) return;
        w.dirty.style = true;
        for (w.children.items) |c| markStyleTree(c, false);
    }

    /// The window of a toplevel with its `wm` state and its renderer.
    const Shown = struct { win: *platform_mod.Window, wms: *wm_mod.State, rend: *render_thread.RenderThread };

    /// The window of `top`, or null when a script deleted the toplevel or
    /// made it a frame again (`wm forget`). Both free the three parts, so
    /// `frame` gets them again after each step that runs a binding.
    fn shownTop(app: *App, top: *const widget.Widget) ?Shown {
        if (!top.live()) return null;
        const win = app.winOf(top) orelse return null;
        return .{ .win = win, .wms = app.wmOf(top), .rend = app.renderOf(top) };
    }

    /// The most layouts in one frame for the changes of Configure and Map
    /// bindings (`frame`).
    const max_relayouts = 4;

    /// True when a frame at `now` comes after the one at `last`. A clock
    /// that a test sets stands between two frames, and a frame at the
    /// same time then asks for no next one, so it does not loop. A clock
    /// that runs can give two frames the same microsecond, and the
    /// second one is still a later frame (ztk#2588).
    fn timeMoved(app: *App, now: i64, last: i64) bool {
        return now != last or app.platform.clockRuns();
    }

    pub fn frame(app: *App, top: *widget.Widget) !bool {
        app.enter();
        defer app.leave();
        // `update geometry` asks for this one frame with no picture. A
        // frame that a script starts inside this one, as `update
        // idletasks` in a binding, has its picture.
        const no_picture = app.no_picture;
        app.no_picture = false;
        if (!no_picture and top.picture_owed) {
            top.picture_owed = false;
            top.dirty.paint = true;
        }
        guest_mod.frames(app, top);
        var on = app.shownTop(top) orelse return false;
        if (on.win.guest != null) if (on.win.onHost()) |h| {
            on.win.scale = h.win.scale;
        };
        const now = app.platform.nowUs();
        const opt_running = @import("animate.zig").tick(app, top, now);
        // The timed answers of the on-screen keyboard: key repeat and
        // the end of the popup of a release.
        @import("osk/keyboard.zig").tick(app, top, now);
        var animating = anim.tick(app, now) or opt_running;
        // A widget moves to its new place (`layout.startSlide`).
        // A frame paints until a paint has no widget on the way.
        if ((app.slide_until_us > 0 and now <= app.slide_until_us) or app.slides_painted) {
            top.dirty.paint = true;
            animating = true;
        }
        // A part that moved in the last frame paints again when the time moved on.
        if (app.anim_more and app.timeMoved(now, app.anim_more_us)) top.dirty.paint = true;
        @import("titlebar.zig").sync(app, top);
        @import("lens.zig").sync(app, top);
        if (app.segments_pending) @import("segments.zig").sync(app);
        // The popup of a key release of the keyboard can run a binding.
        on = app.shownTop(top) orelse return false;
        // `@media (pointer: coarse)` follows the backend.
        if (app.env.coarse != app.platform.touch) {
            app.env.coarse = app.platform.touch;
            app.styles.generation +%= 1;
        }
        // An input that changes nothing, as the release of a key, makes no
        // frame, and its time does not count for a later frame (ztk#1344).
        if (!top.dirty.any() and !app.style_pending and app.styles.generation == app.style_gen) {
            on.rend.dropInput();
            // An animation in its delay draws nothing yet, but it still
            // asks for the next frame, so it starts when its delay ends
            // (ztk#2451).
            if (animating and app.timeMoved(now, app.anim_requested_us)) {
                app.anim_requested_us = now;
                app.requestFrame();
            }
            return false;
        }
        if (on.wms.bar_pending) {
            on.wms.bar_pending = false;
            try @import("widgets/menu.zig").setBar(top, @import("options.zig").get(top, "-menu").text);
        }
        const wall = &app.wall;
        const wall0 = wall.*();
        app.stats.begin(.style, wall0);
        app.restyle();
        @import("ttk/style.zig").reportBad(app);
        @import("dispatch.zig").syncCursorIdle(app, top);
        app.stats.end(.style, wall.*());
        layout.mapTop(top);
        app.stats.begin(.layout, wall.*());
        _ = layout.run(top);
        app.stats.end(.layout, wall.*());
        app.fitTop(top, on.wms);
        top.dirty.style = false;
        top.dirty.measure = false;
        top.dirty.layout = false;
        // A rule of the new width marks the window for the layout below.
        app.mediaCheck(top, on.wms);
        app.containerCheck(top, on.wms);
        // A live region whose text changed is spoken (ztk#2466).
        if (app.a11y_log.live_widgets > 0) @import("a11y.zig").checkLive(app, top, on.win);
        app.syncMinSize(top, on.wms, on.win);
        // The widgets in the title bar: a new room lays out again below.
        @import("titlebar_content.zig").sync(app, top);
        app.reportGeometry(top);
        on = app.shownTop(top) orelse return false;
        // A Configure or Map binding can change the geometry, as a game
        // that packs its panel beside or under its canvas by the shape of
        // the window. Its change gets a layout and its own Configure in
        // this frame; the end of the frame clears the flags, so a change
        // left for later stays undone until another change. A binding that
        // changes the geometry at each layout stops after a few passes.
        var passes: u8 = 0;
        while ((top.dirty.measure or top.dirty.layout) and passes < max_relayouts) : (passes += 1) {
            _ = layout.run(top);
            app.fitTop(top, on.wms);
            top.dirty.measure = false;
            top.dirty.layout = false;
            app.mediaCheck(top, on.wms);
            app.containerCheck(top, on.wms);
            app.syncMinSize(top, on.wms, on.win);
            app.reportGeometry(top);
            on = app.shownTop(top) orelse return false;
        }
        // A window placed from the right or the bottom of the screen stays
        // there when its frame changes size.
        if (on.wms.corner[0] or on.wms.corner[1]) wm_mod.placeWindow(app, top);
        on.wms.geom_asked = false;
        // A script of this frame, as a layout in a binding of `<Configure>`,
        // can have called `update geometry`: the toplevel is then clean and
        // owes its picture, and this frame pays it.
        if (!no_picture and top.picture_owed) {
            top.picture_owed = false;
            top.dirty.paint = true;
        }
        // The containers of the guests have their size now.
        guest_mod.frames(app, top);
        on = app.shownTop(top) orelse return false;
        app.platform.accessChanged(on.win);
        if (on.wms.withdrawn or !top.dirty.paint) {
            top.dirty.measure = false;
            top.dirty.layout = false;
            on.rend.dropInput();
            return false;
        }
        if (guest_mod.laidOut(app, top, animating or anim.anyRunning(app), now)) return true;
        const scale = on.win.scale;
        const dw0: u32 = @intCast(@max(num.pxRound(@as(f64, @floatFromInt(top.geom.w)) * scale), 0));
        const dh0: u32 = @intCast(@max(num.pxRound(@as(f64, @floatFromInt(top.geom.h)) * scale), 0));
        // A window that keeps its pixels at each zoom gives the size of
        // the frame (`Window.pixels`).
        const px = on.win.framePixels(.{ .w = top.geom.w, .h = top.geom.h }, .{ dw0, dh0 });
        const dw = @min(px[0], max_frame);
        const dh = @min(px[1], max_frame);
        app.stats.begin(.paint, wall.*());
        const fr = on.rend.back();
        if (app.platform.touch) app.barsFollow(top, on.win, on.wms);
        fr.time_us = now;
        fr.logical_w = top.geom.w;
        fr.logical_h = top.geom.h;
        app.anim_frame = fr;
        defer app.anim_frame = null;
        // A glyph page that starts again in the frame moves the glyphs
        // that the frame drew before, so the frame paints again (ztk#779).
        app.atlas.beginPaint();
        top.frames +%= 1;
        app.paint_frame = top.frames;
        app.slides_painted = false;
        while (true) {
            fr.reset(app.gpa);
            fr.scene.reset(@max(dw, 1), @max(dh, 1));
            fr.scene.clear = colorF(top.style.background);
            var b = scene_mod.Builder.init(app.gpa, &fr.scene, scale);
            b.materials = on.win.guest == null and app.platform.vtable.setMaterials != null and
                if (app.platform.vtable.hasMaterials) |f| f(app.platform.ptr, on.win) else true;
            app.anim_more = false;
            // The keyboard and the sheet of a combobox move the widgets up.
            @import("lift.zig").update(app, top, now);
            const lift = @import("lift.zig").paint(app, top);
            b.pushOffset(0, -lift);
            try app.paintNode(top, &b);
            b.popOffset();
            try @import("lens.zig").paintLayer(app, top, &b);
            try @import("osk/keyboard.zig").paintLayer(app, top, &b);
            try @import("titlebar.zig").paintBar(app, top, &b);
            try @import("titlebar_content.zig").paintSlots(top, &b);
            try @import("widgets/menudraw.zig").paintBar(app, top, &b);
            try @import("ttk/combobox.zig").paintPopdown(app, top, &b);
            try @import("widgets/menudraw.zig").paintPosted(app, top, &b);
            try @import("grab.zig").paintTip(app, top, &b);
            try @import("dnd.zig").paintDrag(app, top, &b);
            try @import("lamplight.zig").paint(app, top, &b, now);
            try app.paintSplash(now, dw, dh, &b);
            if (!app.atlas.paintAgain()) break;
        }
        // One line when it starts, and not one for each frame (ztk#2574).
        const dropped = app.atlas.images_dropped;
        if (dropped > 0 and top.images_dropped == 0) {
            const Page = @TypeOf(app.atlas.images);
            std.log.warn("ztk: {d} images of a frame are not drawn: the image page of {d} x {d} pixels has no room for them", .{ dropped, Page.page_size, Page.max_rows });
        }
        top.images_dropped = dropped;
        const reduced = app.atlas.images_reduced;
        if (reduced > 0 and top.images_reduced == 0) {
            std.log.warn("ztk: {d} images of a frame are drawn with less detail: one image shows at most {d} of its pixels", .{ reduced, @import("scene.zig").max_image_texels });
        }
        top.images_reduced = reduced;
        // `update geometry`: the paint ran, with the scroll commands and the
        // other scripts of a redisplay. The toplevel owes a picture, and
        // the loop paints and shows it. It is not dirty: a second `update
        // geometry` with no change between costs no paint.
        if (no_picture) {
            app.stats.end(.paint, wall.*());
            top.dirty = widget.Dirty.none;
            top.picture_owed = true;
            app.requestFrame();
            return false;
        }
        // A renderer that cannot map quads gets the layers of `transform`
        // as external images (layers.zig).
        if (!app.platform.target(on.win).maps) try @import("layers.zig").bake(app.gpa, &fr.scene, app.atlas, &app.layer_cache, @intFromPtr(top));
        if (on.win.guest == null) if (app.platform.vtable.setMaterials) |f| f(app.platform.ptr, on.win, fr.scene.backdrops.items);
        const seen = if (app.topOf(top)) |d| &d.atlas_seen else &app.atlas_seen;
        try app.atlas.takePatchesFor(app.gpa, &fr.patches, seen);
        try app.atlas.ext.keepShown(app.gpa, &fr.patches, fr.scene.quads.items);
        app.stats.end(.paint, wall.*());
        app.stats.begin(.render, wall.*());
        if (app.live_resizing) on.rend.submitHere() else on.rend.submit();
        @import("widgets/menupop.zig").paintAll(app, top);
        @import("popover.zig").paintAll(app, top);
        app.stats.end(.render, wall.*());
        top.dirty = widget.Dirty.none;
        // The report before the paint did not see these changes, and the
        // next frame can skip its report when no widget is dirty.
        if (app.paint_moved) {
            app.paint_moved = false;
            app.reportGeometry(top);
        }
        app.no_slide = false;
        app.anim_more_us = now;
        app.frames += 1;
        app.last_frame_us = app.loop.clock.now(app.loop.clock.ctx);
        if (!app.capture_frame) app.last_change_us = app.last_frame_us;
        app.capture_frame = false;
        if (app.dbg.trace.mask != 0) @import("debug.zig").frame(app, top, wall.*() - wall0);
        if (app.frames == 1) app.stats.first_frame_us = wall.*() - app.start_us;
        app.stats.frameDone(wall.*());
        if (app.frame_hook) |f| f(app, wall.*());
        if (app.webview_frame) |f| f(app);
        if (app.splash_sound) {
            app.splash_sound = false;
            _ = app.it.eval(@import("splash.zig").jingle) catch {};
        }
        // An animation asks for the next frame. The restyle of this frame
        // can start a transition after the tick above (ztk#938).
        if (anim.anyRunning(app)) animating = true;
        // The time must move on, so a frame at the same time (a manual clock) does not loop.
        if ((animating or app.anim_more) and app.timeMoved(now, app.anim_requested_us)) {
            app.anim_requested_us = now;
            app.requestFrame();
        }
        return true;
    }

    /// Starts the fade of the splash now, unless it started.
    pub fn skipSplash(app: *App) void {
        const hold = @import("splash.zig").hold_us;
        const now = app.platform.nowUs();
        if (now - app.splash_t0 < hold) app.splash_t0 = now - hold;
        app.requestFrame();
    }

    /// Paints the splash over the first frames, while it plays and fades.
    fn paintSplash(app: *App, now: i64, dw: u32, dh: u32, b: *scene_mod.Builder) !void {
        const splash = @import("splash.zig");
        if (app.splash_art == .none) return;
        if (app.splash == null) {
            app.splash = splash.make(app.gpa, app.io, &app.fonts, app.splash_art, @max(dw, 1), @max(dh, 1)) catch |e| blk: {
                std.log.warn("ztk: no splash: {s}", .{@errorName(e)});
                break :blk null;
            };
            app.splash_t0 = now;
            app.splash_sound = app.splash != null;
            if (app.splash == null) {
                app.splash_art = .none;
                return;
            }
        }
        const s = &app.splash.?;
        const t = now - app.splash_t0;
        const alpha = splash.opacity(t - splash.hold_us);
        if (alpha <= 0) {
            // The fade is over: the app alone from now on.
            s.deinit(app.gpa);
            app.splash = null;
            app.splash_art = .none;
            return;
        }
        try s.paint(b, app.atlas, t, alpha);
        app.anim_more = true;
    }

    fn wallNow() i64 {
        return loop.system_clock.now(null);
    }

    /// Runs the collection that a child app asked for, before a wait for
    /// an event, out of each callback of a widget. The collector itself
    /// refuses when a frame of the interpreter is not safe. Only the
    /// owner app collects: the children share its heap.
    pub fn collectIfDue(app: *App) void {
        if (!app.hub.collect_due or app.callback_depth != 0) return;
        if (app.hub.apps.items.len == 0 or app.hub.apps.items[0] != app) return;
        app.hub.collect_due = false;
        app.it.collect();
        if (app.hub.trim_due) {
            app.hub.trim_due = false;
            // A sweep keeps the free pages that the heap fills before its
            // next collection. A child that went leaves no such growth to
            // come, so the pool keeps only the pages that the host asked for.
            if (app.it.heap.pool) |*p| _ = p.trim(app.it.heap.keep_min);
            @import("hub.zig").giveBack();
        }
    }

    /// See `compact.zig`. A compact makes each compiled script invalid, so
    /// `script_gen` counts up.
    pub fn maybeCompact(app: *App) bool {
        return compact.maybe(app);
    }

    /// Adds the variable traces of each widget again. A compact of the
    /// interpreter does not keep them.
    pub fn retraceAll(app: *App) void {
        // A script can replace `trace`, so the table can change during the walk.
        app.enter();
        defer app.leave();
        var list: std.ArrayListUnmanaged(*Widget) = .empty;
        defer list.deinit(app.gpa);
        list.ensureTotalCapacity(app.gpa, app.widgets.count()) catch return;
        var iter = app.widgets.valueIterator();
        while (iter.next()) |w| list.appendAssumeCapacity(w.*);
        for (list.items) |w| {
            if (w.alive()) if (w.class.retrace) |f| f(w);
        }
    }

    /// Waits until each render thread showed its submitted frames.
    pub fn flushRender(app: *App) void {
        if (app.render_ready) app.render.flush();
        for (app.tops.items) |t| if (app.topOf(t)) |d| d.render.flush();
        const ps = &app.menu_pops;
        for (ps.live[0..ps.n]) |*p| p.render.flush();
        for (ps.ghosts[0..ps.ng]) |*p| p.render.flush();
        @import("popover.zig").flush(app, false);
    }

    /// As `flushRender`, and stops the draws of the held frames of the
    /// animations. Call it before the image of a window is read at the exit.
    pub fn stopRenders(app: *App) void {
        if (app.render_ready) app.render.stopHeld();
        for (app.tops.items) |t| if (app.topOf(t)) |d| d.render.stopHeld();
        // The popups of the menus draw on threads of their own, and the
        // screenshot puts their images over the window.
        const ps = &app.menu_pops;
        for (ps.live[0..ps.n]) |*p| p.render.stopHeld();
        for (ps.ghosts[0..ps.ng]) |*p| p.render.stopHeld();
        @import("popover.zig").flush(app, true);
    }

    /// The scene of the last frame that was drawn. In threaded mode, call it after `update`.
    pub fn lastScene(app: *App) *const scene_mod.Scene {
        return &app.render.lastFrame().scene;
    }

    /// Runs frames and passes until no work is left, as `update` needs.
    pub fn flush(app: *App) ztcl.Error!void {
        defer @import("textinput.zig").sync(app);
        var i: u8 = 0;
        while (i < 8) : (i += 1) {
            if (app.root == null) return;
            const drew = app.frameAll();
            const worked = try app.pass();
            if (!drew and !worked) return;
        }
        // The last pass can change widgets, for example with a `fileevent`
        // handler that runs on each pass. A frame after it shows those
        // changes, so `ztk::snapshot` gives the state of the widgets.
        _ = app.frameAll();
    }

    /// Runs `frame` for the main window and for each toplevel. It returns
    /// true when one of them drew.
    pub fn frameAll(app: *App) bool {
        const root = app.root orelse return false;
        var drew = app.frame(root) catch |e| blk: {
            app.frameError(e);
            break :blk false;
        };
        var k: usize = 0;
        while (k < app.tops.items.len) : (k += 1) {
            const t = app.tops.items[k];
            if (app.frame(t) catch false) drew = true;
        }
        return drew;
    }

    /// True when a wait can end: a timer, an idle entry, or a live backend exists.
    pub fn canWait(app: *App) bool {
        return app.platform.live or app.loop.nextTimeoutUs() != null or app.inbox_owed > 0 or app.inbox_sources > 0 or ztclSource(app.it);
    }

    /// True when a run with no live backend has work other than a weak
    /// caret timer.
    fn canWaitStrong(app: *App) bool {
        return app.platform.live or app.loop.hasStrongWork() or app.inbox_owed > 0 or ztclSource(app.it);
    }

    /// True when the loop of ztcl has work that can come at any time:
    /// channels with a handler of `fileevent`, or the message queue of
    /// the thread (the capabilities `thread` and `event`), which has the
    /// results of `thread::send -async`.
    fn ztclSource(it: *ztcl.Interp) bool {
        if (ztcl.event.hasWatches(it) or ztcl.device.active(it)) return true;
        if (comptime !ztcl.thread.supported) return false;
        return ztcl.thread.canWake(it);
    }

    pub fn handleEvent(app: *App, ev: event.Event) void {
        // A binding can destroy the toplevel of the event, and the code
        // after the binding reads its state.
        app.enter();
        defer app.leave();
        if (ev == .app_command) return app.appCommand(ev.app_command.command);
        if (ev == .lifecycle) return app.lifecycle(ev.lifecycle.state);
        if (ev == .open) return app.openEvent(ev.open.text, ev.open.file);
        if (ev == .shared) return @import("share.zig").handleEvent(app, ev.shared);
        // The menu decides, and not the window: it can be the key window, of
        // another app of the hub.
        if (ev == .menu) return @import("widgets/menu.zig").handleEvent(app, ev.menu.menu, ev.menu.entry, ev.menu.action);
        if (ev == .font_panel) return @import("dialogs.zig").handlePanel(app, ev.font_panel);
        if (ev == .native) return if (app.on_native) |f| f(app, ev.native.handle, ev.native.kind);
        // A window that is gone has no events. Compare the pointer only.
        if (@import("widgets/menupop.zig").handleEvent(app, ev)) return;
        if (@import("popover.zig").handleEvent(app, ev)) return;
        const top = app.topOfWindow(ev.window() orelse return) orelse {
            // The popup under a finger closed before the finger went up. The
            // gesture must end, or the next finger does nothing.
            if (ev == .touch and (ev.touch.phase == .ended or ev.touch.phase == .cancelled)) if (app.root) |r| {
                var t = ev.touch;
                t.phase = .cancelled;
                app.finger(t, r);
            };
            return;
        };
        // An input that changes nothing, as the release of a key, makes no
        // frame, so its time does not wait for the frame of a later blink
        // or timer (ztk#1344).
        const input = switch (ev) {
            .motion, .button, .key, .scroll, .touch, .preedit, .commit => true,
            else => false,
        };
        defer if (input and top.alive() and !top.dirty.any() and !app.style_pending) app.renderOf(top).dropInput();
        switch (ev) {
            .motion => |m| {
                app.renderOf(top).noteInput(m.time_ms);
                // A drag (a scrollbar, a sash) moves what it moves with the
                // pointer: no slide of the layout (ztk#1957).
                if (m.mods.button1 or m.mods.button2 or m.mods.button3) app.no_slide = true;
            },
            .button => |b| app.renderOf(top).noteInput(b.time_ms),
            .key => |k| app.renderOf(top).noteInput(k.time_ms),
            .scroll => |s| {
                app.renderOf(top).noteInput(s.time_ms);
                // A scroll moves the content with the fingers or the wheel,
                // as a scrolled frame of `place` does: no slide (ztk#1957).
                app.no_slide = true;
            },
            .touch => |t| app.renderOf(top).noteInput(t.time_ms),
            .pinch => |p| app.renderOf(top).noteInput(p.time_ms),
            .preedit, .commit => app.renderOf(top).noteInput(null),
            else => {},
        }
        switch (ev) {
            .resize => |r| {
                // A backend can report any size.
                top.geom.w = std.math.clamp(r.size.w, 1, max_window);
                top.geom.h = std.math.clamp(r.size.h, 1, max_window);
                const wms = app.wmOf(top);
                wms.bar_resized = r.by_bar;
                if (r.by_bar and wms.geom_asked) wm_mod.refitAfterBar(top, wms);
                app.no_slide = true;
                top.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
                // The backend sends a resize when the drawn frame changes.
                @import("titlebar.zig").sync(app, top);
                @import("titlebar_content.zig").resized(app, top);
                // A turn of the phone changes the form of the keyboard.
                @import("osk/keyboard.zig").resized(app, top);
            },
            .close => app.closeTop(top),
            .frame => |fr| {
                if (app.topOf(top)) |d| d.frame_requested = false else app.frame_requested = false;
                // The steps of the game loop run before the frame, so the frame shows them.
                if (app.game) |g| {
                    g.frame(app, top, fr.time_us);
                    if (!top.alive()) return;
                }
                _ = app.frame(top) catch |e| app.frameError(e);
            },
            .focus => |f| {
                if (app.game) |g| g.focus(app, top, f.focused);
                if (top.alive()) focus_mod.windowFocusAt(app, top, f.focused, .{ .grab = f.grab });
            },
            .scale => top.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true }),
            .motion, .button, .leave, .key, .scroll, .preedit, .commit, .delete_surrounding, .cursor_move => {
                // The on-screen keyboard takes a press on its keys.
                if (@import("osk/keyboard.zig").pointer(app, top, ev)) return;
                // Above the keyboard the widgets show higher (lift.zig).
                const e = @import("lift.zig").shift(app, top, ev);
                // An in-app drag sees the event first (dnd.zig).
                if (app.dnd.session != null) @import("dnd.zig").pointer(app, e, top);
                if (guest_mod.input(app, top, e)) return;
                app.input += 1;
                defer app.input -= 1;
                app.input_at_us = app.platform.nowUs();
                if (top.alive()) dispatch.handleIn(app, e, top);
            },
            .touch => |tc| {
                if (@import("osk/keyboard.zig").touch(app, top, tc.id, tc.phase, tc.x, tc.y)) return;
                const e = @import("lift.zig").shift(app, top, ev);
                if (guest_mod.input(app, top, e)) return;
                app.finger(e.touch, top);
            },
            .pinch => {
                if (guest_mod.input(app, top, @import("lift.zig").shift(app, top, ev))) return;
                app.input += 1;
                defer app.input -= 1;
                @import("gesture.zig").trackpad(app, @import("lift.zig").shift(app, top, ev).pinch, top);
            },
            .insets => |in| {
                const st = app.wmOf(top);
                if (std.meta.eql(st.insets, in.safe) and st.keyboard == in.keyboard) return;
                // A drawn menu bar starts at the top inset (menudraw.zig), so
                // a change of the top lays out again; the keyboard repaints.
                const relayout = st.insets.top != in.safe.top;
                st.insets = in.safe;
                st.keyboard = in.keyboard;
                // The widgets move above the keyboard (lift.zig).
                top.invalidate(.{ .style = false, .measure = false, .layout = relayout, .paint = true });
                app.virtualEvent(top, "Insets");
            },
            .lifecycle => {},
            .appearance => {
                app.followSystemColors();
                app.followSystem();
                app.followMotion();
                app.followFontRender();
            },
            // A browser sends no event of a tray or a global shortcut.
            .tray => |tr| if (comptime !@import("builtin").cpu.arch.isWasm()) @import("tray.zig").handleEvent(app, tr.id, tr.action),
            .hotkey => |hk| if (comptime !@import("builtin").cpu.arch.isWasm()) @import("hotkey.zig").handleEvent(app, hk.id),
            .thumb => |th| @import("winapi.zig").handleThumb(app, th.window, th.index),
            .drop => |dr| @import("dnd.zig").handleEvent(app, dr, top),
            .app_command, .menu, .native, .open, .shared, .font_panel => {},
        }
    }

    /// A finger at a point of the toplevel `top`: its touch events, and the
    /// gestures of the first finger. A finger in a popup comes here with
    /// its point in the toplevel (menupop.zig, popover.zig).
    pub fn finger(app: *App, t: @FieldType(event.Event, "touch"), top: *Widget) void {
        app.input += 1;
        defer app.input -= 1;
        app.input_at_us = app.platform.nowUs();
        dispatch.touchFinger(app, t, top);
        if (top.alive()) @import("gesture.zig").feed(app, t, top);
    }

    /// Sends the virtual event `<<name>>` to a widget.
    /// A change of the undo history of a text or a canvas: the documents
    /// of `-history` follow it at the next idle time (document.zig).
    pub fn historyChanged(app: *App, w: *Widget) void {
        @import("document.zig").historyChanged(app, w);
    }

    pub fn virtualEvent(app: *App, w: *Widget, name: []const u8) void {
        app.virtualEventData(w, name, "");
    }

    /// Sends the virtual event `<<name>>` with `data` (`%d`) to a widget.
    pub fn virtualEventData(app: *App, w: *Widget, name: []const u8, data: []const u8) void {
        if (!w.alive()) return;
        const ev: bind.WidgetEvent = .{ .type = .virtual, .widget = w, .virtual = name, .data = data, .serial = dispatch.nextSerial(app) };
        bind.deliver(app, &ev);
    }

    /// A URL or a file that the system opens in the app (ztk#904): the
    /// virtual event `<<OpenURL>>` or `<<OpenFile>>` on `.` with the URL or
    /// the path in `%d`. A script of Tk for macOS has the procs
    /// `::tk::mac::LaunchURL` and `::tk::mac::OpenDocument`, and the core
    /// calls the one that the script has, with the URL or the path.
    ///
    /// The backend gives the path of the host of a file. The script gets
    /// the path of its file commands (`scriptpaths.zig`). In the jail of a
    /// root folder, a file out of the root, such as a file of Finder or of
    /// the Inbox of an iOS app, is first copied to `/ztk-opened` of the
    /// root, so the script can read it; a copy replaces the last one of
    /// the same name.
    pub fn openEvent(app: *App, host_text: []const u8, file: bool) void {
        var owned: ?[]u8 = null;
        defer if (owned) |o| app.gpa.free(o);
        const text = if (file) blk: {
            owned = app.openedPath(host_text) orelse return;
            break :blk owned.?;
        } else host_text;
        const proc = if (file) "::tk::mac::OpenDocument" else "::tk::mac::LaunchURL";
        const has_proc = app.it.findCommand(proc) != null;
        if (file and !has_proc and @import("documents.zig").wantsOpen(app)) {
            var script: std.ArrayList(u8) = .empty;
            defer script.deinit(app.gpa);
            script.appendSlice(app.gpa, "ztk::documents open ") catch return;
            bind.appendQuoted(app.gpa, &script, text) catch return;
            app.callback(script.items);
        }
        if (has_proc) {
            var script: std.ArrayList(u8) = .empty;
            defer script.deinit(app.gpa);
            script.appendSlice(app.gpa, proc) catch return;
            script.append(app.gpa, ' ') catch return;
            bind.appendQuoted(app.gpa, &script, text) catch return;
            app.callback(script.items);
        }
        if (app.root) |r| app.virtualEventData(r, if (file) "OpenFile" else "OpenURL", text);
    }

    /// A step of the life of a mobile app: a virtual event on `.`, and a
    /// full draw of each window when the system gives a new surface.
    pub fn lifecycle(app: *App, state: event.Lifecycle) void {
        if (app.game) |g| g.lifecycle(app, state);
        const name: ?[]const u8 = switch (state) {
            .foreground => "AppForeground",
            .background => "AppBackground",
            .low_memory => "LowMemory",
            .terminate => "AppTerminate",
            .surface_lost => null,
            .surface_ready => null,
        };
        if (state == .surface_ready or state == .foreground) {
            if (app.root) |r| r.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
            for (app.tops.items) |t| t.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        }
        if (name) |n| if (app.root) |r| app.virtualEvent(r, n);
    }

    /// The path of the script of the file `host` that the system opens,
    /// owned: the path in the root, or the path of a copy in the root.
    fn openedPath(app: *App, host: []const u8) ?[]u8 {
        const it = app.it;
        const root = it.fs.path;
        const mapped = scriptpaths.toScript(it, host) catch return null;
        if (it.fs.host or root.len == 0 or mapped.ptr != host.ptr) return app.gpa.dupe(u8, mapped) catch null;
        // The web build and an image with no operating system have no
        // file system of the host, and no app opens a file in them.
        if (comptime (@import("builtin").cpu.arch.isWasm() or @import("builtin").os.tag == .freestanding)) return null;
        const io = app.io orelse return null;
        const base = std.fs.path.basename(host);
        if (base.len == 0 or std.mem.eql(u8, base, "..")) return null;
        const cwd = std.Io.Dir.cwd();
        const dir = std.fmt.allocPrint(app.gpa, "{s}/ztk-opened", .{root}) catch return null;
        defer app.gpa.free(dir);
        cwd.createDirPath(io, dir) catch return null;
        const data = cwd.readFileAlloc(io, host, app.gpa, .limited(1 << 30)) catch return null;
        defer app.gpa.free(data);
        const dest = std.fmt.allocPrint(app.gpa, "{s}/{s}", .{ dir, base }) catch return null;
        defer app.gpa.free(dest);
        cwd.writeFile(io, .{ .sub_path = dest, .data = data }) catch return null;
        return std.fmt.allocPrint(app.gpa, "/ztk-opened/{s}", .{base}) catch null;
    }

    /// Runs the `WM_DELETE_WINDOW` script of a toplevel, or destroys it.
    pub fn closeTop(app: *App, top: *Widget) void {
        const st = app.wmOf(top);
        if (st.delete_held) |v| {
            if (st.delete_script != null) return app.callbackWith(v, "");
        }
        if (st.delete_script) |script| {
            const copy = app.gpa.dupe(u8, script) catch return;
            defer app.gpa.free(copy);
            app.callback(copy);
        } else {
            widget.destroy(top);
        }
    }

    /// A command of the application menu, as Tk on macOS maps it to the script.
    fn appCommand(app: *App, cmd: event.AppCommand) void {
        const name = switch (cmd) {
            .about => "tkAboutDialog",
            .settings => "::tk::mac::ShowPreferences",
            .quit => "::tk::mac::Quit",
            .reopen => "::tk::mac::ReopenApplication",
        };
        if (app.it.findCommand(name) != null) return app.callback(name);
        if (cmd == .reopen) return app.callback("if {[wm state .] eq \"withdrawn\"} { wm deiconify . }");
        if (cmd != .quit) return;
        if (app.root) |r| if (r.alive()) app.closeTop(r);
    }

    /// Runs the first call of `gen_queue`. An error, such as a window that
    /// is gone, drops the event.
    fn runQueued(app: *App) void {
        const words = app.gen_queue.orderedRemove(0);
        defer freeWords(app.gpa, words);
        if (app.gen_mark) |m| app.gen_mark = if (m == 0) null else m - 1;
        const a = app.it.alloc();
        const vals = a.alloc(ztcl.Value, words.len) catch return;
        for (words, vals) |w, *v| v.* = .{ .str = w };
        _ = dispatch.cmdEvent(app.it, vals, null) catch {};
    }

    /// Ends the scan range that `enterHost` opened around the scripts of an
    /// event. The collector runs only inside a range, and `evalScript`,
    /// which runs a binding, opens none: all that a binding made stayed. The
    /// range starts in the loop, so the collector also sees what the frames
    /// of the dispatch hold. At its end a cancel is over, as at the end of
    /// a script that the loop runs with no range.
    fn leaveRange(app: *App) void {
        const it = app.it;
        it.leaveHost();
        if (it.nest != 0 or it.heap.scopes != 0) return;
        it.cancel_unwinding = false;
        // ztcl knows which cancel ends with a script of the loop: an empty
        // one, with no range, ends it.
        if (it.cancel_flags.load(.acquire) == 0) return;
        _ = it.evalScript(it.scriptOfText("") catch return) catch {};
    }

    /// Runs the events of `event generate -when`, as Tk puts them on the
    /// queue of Tcl, and tells if there was one. An event that one of them
    /// queues waits for the next call.
    fn runQueue(app: *App) bool {
        const had_focus = app.focus_queue.items.len > 0;
        if (!had_focus and app.gen_queue.items.len == 0) return false;
        app.it.enterHost();
        defer app.leaveRange();
        focus_mod.runQueued(app);
        var queued = app.gen_queue.items.len;
        const had = queued > 0 or had_focus;
        while (queued > 0 and app.gen_queue.items.len > 0) : (queued -= 1) app.runQueued();
        return had;
    }

    pub fn freeWords(gpa: std.mem.Allocator, words: [][]u8) void {
        for (words) |w| gpa.free(w);
        gpa.free(words);
    }

    fn pass(app: *App) ztcl.Error!bool {
        if (app.flush_output) |f| f();
        app.enter();
        defer app.leave();
        app.platform.poll(app.gpa, &app.events) catch return error.OutOfMemory;
        app.hub.route(app);
        @import("focus.zig").claimPass(app);
        dispatch.collapse(&app.events, app.event_head);
        // The requests of the other apps of a shared display.
        if (app.shared_display) |sh| sh.vt.serve(sh.ctx);
        // A frame of the backend is no work of the script: the idle
        // entries run after it, as in Tk, also while an animation asks for
        // a frame at each pass (ztk#2300).
        var had_events = false;
        for (app.events.items[app.event_head..]) |ev| {
            if (ev != .frame) had_events = true;
        }
        var had_queued = false;
        app.stats.begin(.events, app.wall());
        while (app.event_head < app.events.items.len) {
            // Copy the event: a callback can poll and move the queue.
            const ev = app.events.items[app.event_head];
            app.event_head += 1;
            // The layout and the Map events of a frame come after the events
            // that a script queued, as the idle callbacks of Tk do.
            if (ev == .frame and app.runQueue()) had_queued = true;
            app.it.enterHost();
            defer app.leaveRange();
            app.handleEvent(ev);
        }
        app.events.clearRetainingCapacity();
        app.event_head = 0;
        if (app.runQueue()) had_queued = true;
        app.stats.end(.events, app.wall());
        const timers = try app.loop.runTimers();
        var ran = had_events or timers or had_queued;
        if (app.inbox_pending.swap(false, .acquire)) {
            if (app.inbox_drain) |f| if (f(app)) {
                ran = true;
            };
        }
        // The handlers of `fileevent` are in the loop of ztcl: one pass of
        // it with no wait runs the handlers of the channels that are ready.
        if (ztcl.event.hasWatches(app.it)) {
            if (try ztcl.event.doOne(app.it, false, false)) ran = true;
        }
        // The readings of the watches of ztcl::device, which the host
        // posts from its own threads.
        if (try ztcl.device.serve(app.it, app.it)) ran = true;
        // The messages of other threads to the main thread, such as the
        // result of `thread::send -async`, are in the queue of the worker
        // of the interpreter: the loop of ztcl serves it, so this loop
        // does too.
        if (comptime ztcl.thread.supported) {
            if (try ztcl.thread.serve(app.it, 64)) ran = true;
        }
        if (!ran) ran = try app.loop.runIdle();
        // An event or a timer can move the focus or change the text: the
        // input method of the backend hears of it now, also with no `update`.
        if (ran) @import("textinput.zig").sync(app);
        return ran;
    }

    /// One pass: window events, then due timers, then idle entries when
    /// the first two did no work. With `wait`, it blocks until work exists.
    /// Gives false when it did no work.
    pub fn doOneEvent(app: *App, wait: bool) ztcl.Error!bool {
        if (wait) app.loop.turns +%= 1;
        if (wait) app.collectIfDue();
        if (wait) if (app.wait_step) |step| if (try step(app)) return true;
        const frames = app.frames;
        const scripts = app.hub.scripts;
        if (!wait) if (app.platform.vtable.framesNow) |f| f(app.platform.ptr);
        if (try app.passAll()) {
            app.hub.scripts +%= 1;
            return true;
        }
        if (!wait) return false;
        // A frame is no work, but a script that ran in it is: a binding of
        // <Configure>, or what came in an `update` of it. It can have ended
        // the wait of the caller, so the caller looks at it before the loop
        // waits or gives up (ztk#2575). An `update` takes no part in this:
        // a binding that runs at each frame of an animation would hold it.
        if (app.hub.scripts != scripts) return true;
        // A pass that only drew a frame did no work of the script, but the
        // frame can be the last one of --exit-after-frames: the loop looks
        // at the count before the wait, so no extra frame comes.
        if (app.frames != frames and app.shouldStop()) return false;
        var timeout = if (app.hub.apps.items.len > 1) app.hub.nextTimeoutUs(app.loop.nextTimeoutUs()) else app.loop.nextTimeoutUs();
        // A channel with a handler can become ready at any time: the
        // thread of chanwake.zig ends the wait then. With no such thread
        // the wait ends after 5 ms to look at it again.
        var armed = false;
        // The timers of ztcl, such as the time of `vwait -timeout`.
        if (try ztcl.event.nextDue(app.it)) |due| {
            // An embedder with no event clock has no timers of ztcl.
            const saved = app.it.result;
            if (ztcl.event.monotonicMicros(app.it)) |t| {
                const us = @max(due - t, 0);
                timeout = @min(timeout orelse us, us);
            } else |_| app.it.result = saved;
        }
        if (ztcl.event.hasWatches(app.it)) {
            switch (app.armChannels()) {
                .armed => armed = true,
                .ready => timeout = 0,
                .poll => timeout = @min(timeout orelse 5000, 5000),
            }
        }
        defer if (armed) app.chan_wake.?.disarm();
        // Another app of a shared display can ask at any time.
        if (app.shared_display != null) timeout = @min(timeout orelse 5000, 5000);
        // A host thread cannot wake the wait to give a reading of
        // ztcl::device, so the wait ends after poll_us to look again.
        if (ztcl.device.active(app.it)) timeout = @min(timeout orelse ztcl.device.poll_us, ztcl.device.poll_us);
        // Another thread can send to this one at any time. With a wake of
        // the backend, each new message ends the wait (#827); with none,
        // the wait ends after 5 ms to look at the queue again. The inbox
        // of `post` follows the same rule.
        if (app.inbox_drain != null and !app.platform.canWake()) timeout = @min(timeout orelse 5000, 5000);
        if (comptime ztcl.thread.supported) {
            if (ztcl.thread.canWake(app.it)) {
                if (!app.hookThreads()) timeout = @min(timeout orelse 5000, 5000);
            } else app.unhookThreads();
        }
        if (timeout == null and !armed and !app.platform.live and app.inbox_owed == 0 and app.inbox_sources == 0) {
            // Nothing can come but a frame that the window holds back for
            // its pace: its bindings run now, before the caller gives up.
            const f = app.platform.vtable.framesNow orelse return false;
            f(app.platform.ptr);
            if (try app.passAll()) app.hub.scripts +%= 1;
            return app.hub.scripts != scripts;
        }
        timeout = app.captureTimeout(timeout);
        app.platform.wait(timeout);
        app.captureIdle();
        if (try app.passAll()) app.hub.scripts +%= 1;
        return app.hub.scripts != scripts;
    }

    /// One pass of this app, then of the other apps of the hub: Tk has one
    /// event loop for each thread, so an update in a child interp also
    /// lays out and draws the windows of its parent.
    fn passAll(app: *App) ztcl.Error!bool {
        var ran = try app.passCharged();
        // A pass can end its own app or another one, so the place in the
        // list is found again after each pass.
        const apps = &app.hub.apps;
        var i: usize = 0;
        while (i < apps.items.len) {
            const a = apps.items[i];
            if (a != app) if (try @import("childapp.zig").pass(app, a)) {
                ran = true;
            };
            if (std.mem.indexOfScalar(*App, apps.items, a)) |at| i = at + 1;
        }
        return ran;
    }

    /// `pass`, with the heap work charged to the interpreter of the app:
    /// an `update` in a child also runs the pass of its parent, and the
    /// loop of the parent runs the pass of each child (ztk#2449).
    pub fn passCharged(app: *App) ztcl.Error!bool {
        if (app.hub.apps.items.len <= 1) return app.pass();
        const prev = childapp.chargeTo(app.it);
        defer childapp.restore(app.it, prev);
        return app.pass();
    }

    /// Sets the message hook of the main thread of ztcl to the wake of
    /// the backend. Gives false when the backend has no wake.
    fn hookThreads(app: *App) bool {
        if (!app.platform.canWake()) return false;
        const w: ?*anyopaque = @ptrCast(app.it.worker);
        if (w != app.hook_worker) {
            if (!ztcl.thread.setMessageHook(app.it, threadWake, app)) return false;
            app.hook_worker = w;
        }
        return true;
    }

    /// Gives the descriptors of the channels with a handler to the thread
    /// of chanwake.zig. `.ready` when a channel can read from its buffer
    /// now, `.poll` when the loop must poll: no wake of the backend, a
    /// channel with no descriptor, a probe of `vwait -readable`, a watch
    /// of ztcl::device, or too many channels.
    fn armChannels(app: *App) enum { armed, ready, poll } {
        const cwm = @import("chanwake.zig");
        // A build of ztcl with no channels (an image with no operating
        // system) has no descriptor to wait for.
        if (comptime !@hasField(@TypeOf(app.it.chans), "table")) return .poll;
        if (!app.platform.canWake() or ztcl.device.active(app.it)) return .poll;
        const s = app.it.events orelse blk: {
            var root = app.it;
            while (root.parent) |p| root = p;
            break :blk root.events orelse return .poll;
        };
        if ((s.watches.items.len + s.probes.items.len) * 2 > cwm.max) return .poll;
        var wants: [cwm.max]cwm.Want = undefined;
        var n: usize = 0;
        for (s.watches.items) |w| {
            const want = ztcl.chan.wanted(w.it, w.name) orelse return .poll;
            if (want.ready) return .ready;
            if (want.wfd != want.fd and want.write) {
                wants[n] = .{ .fd = want.wfd, .read = false, .write = true };
                n += 1;
                if (want.read) {
                    wants[n] = .{ .fd = want.fd, .read = true, .write = false };
                    n += 1;
                }
            } else {
                wants[n] = .{ .fd = want.fd, .read = want.read, .write = want.write };
                n += 1;
            }
        }
        // The channels of `vwait -readable` and `-writable`.
        for (s.probes.items) |p| {
            const fds = ztcl.chan.probeFds(p.it, p.name) orelse return .poll;
            if (p.write) {
                wants[n] = .{ .fd = fds.wfd, .read = false, .write = true };
            } else {
                if (fds.ready) return .ready;
                wants[n] = .{ .fd = fds.fd, .read = true, .write = false };
            }
            n += 1;
        }
        if (app.chan_wake == null) app.chan_wake = cwm.ChanWake.init(app.gpa, threadWake, app);
        const cw = app.chan_wake orelse return .poll;
        return if (cw.arm(wants[0..n])) .armed else .poll;
    }

    /// Removes the message hook when no other thread can send: each
    /// thread is idle in thread::wait, so no wake can come. Without this
    /// the hook of a thread that was busy once stays set (#827, ztk#1431).
    fn unhookThreads(app: *App) void {
        if (app.hook_worker == null) return;
        _ = ztcl.thread.setMessageHook(app.it, null, null);
        app.hook_worker = null;
    }

    /// The callbacks of the app for the other apps of a shared display.
    pub fn sharedHost(app: *App) platform_mod.SharedHost {
        return @import("clipboard.zig").sharedHost(app);
    }

    /// Marks the inbox and ends the wait of the main thread. Safe from
    /// any thread.
    pub fn post(app: *App) void {
        app.inbox_pending.store(true, .release);
        app.platform.wake();
    }

    /// The message hook: it runs on the thread that sends, with the lock
    /// of the thread group held, so it only signals the backend.
    fn threadWake(ctx: ?*anyopaque) void {
        const app: *App = @ptrCast(@alignCast(ctx.?));
        app.platform.wake();
    }

    /// Runs passes until `.` is deleted, or until no work can come.
    /// True when the loop must end: after the frames of `max_frames`, or
    /// after a stop signal.
    pub fn shouldStop(app: *const App) bool {
        if (app.stop_signal.load(.acquire)) return true;
        if (app.max_frames) |m| if (app.frames >= m) return true;
        // A capture with no count of frames ends when no change drew a
        // frame for `capture_end_us` on the clock of the loop.
        if (app.capture and app.max_frames == null and
            app.loop.clock.now(app.loop.clock.ctx) - app.last_change_us >= capture_end_us) return true;
        return false;
    }

    /// The time on the clock of the loop after which a capture run draws
    /// an idle window again.
    pub const idle_frame_us: i64 = 1_000_000;
    /// The time on the clock of the loop with no changed frame after which
    /// a capture run with no count of frames (`--screenshot` only) ends.
    pub const capture_end_us: i64 = 60 * 1_000_000;

    /// Starts a capture run: the marks of the frames start at the clock
    /// of the loop now.
    pub fn startCapture(app: *App) void {
        app.capture = true;
        app.last_frame_us = app.loop.clock.now(app.loop.clock.ctx);
        app.last_change_us = app.last_frame_us;
    }

    /// In a capture run, the wait of the loop ends at the next frame of
    /// an idle window. Null stays null: with no timer, no frame can come.
    fn captureTimeout(app: *App, timeout: ?i64) ?i64 {
        const t = timeout orelse return null;
        if (!app.capture) return t;
        const left = idle_frame_us - (app.loop.clock.now(app.loop.clock.ctx) - app.last_frame_us);
        return @min(t, @max(left, 0));
    }

    /// In a capture run, asks for a frame of each toplevel when no frame
    /// came for `idle_frame_us` on the clock of the loop.
    fn captureIdle(app: *App) void {
        if (!app.capture or app.root == null) return;
        if (app.loop.clock.now(app.loop.clock.ctx) - app.last_frame_us < idle_frame_us) return;
        app.capture_frame = true;
        app.last_frame_us = app.loop.clock.now(app.loop.clock.ctx);
        const dirty: widget.Dirty = .{ .style = false, .measure = false, .layout = false, .paint = true };
        app.root.?.invalidate(dirty);
        for (app.tops.items) |t| if (t.alive()) t.invalidate(dirty);
    }

    pub fn run(app: *App) ztcl.Error!void {
        while (app.root != null) {
            if (app.shouldStop()) return;
            if (!app.platform.live and !app.canWaitStrong()) {
                // Only weak caret timers are left. Draw the frames that are
                // due now, with no wait. The virtual clock does not move.
                while (try app.doOneEvent(false) and app.root != null) {
                    if (app.shouldStop()) return;
                }
                return;
            }
            _ = app.maybeCompact();
            const worked = try app.doOneEvent(true);
            if (!worked and !app.canWait()) return;
        }
    }

    /// Runs the main script one top-level command at a time. A `vwait` or
    /// `tkwait` that is a top-level command runs here, with no script on
    /// the stack, so the loop can compact. A compact makes the compiled
    /// form invalid, so the parser starts again after the wait.
    pub fn runScript(app: *App, text: []const u8) ztcl.Error!void {
        const it = app.it;
        // As `Interp.evalTop`: the forms of a number and of a list in the
        // release of the interpreter, for the parse too. Tcl 9.1 reads 010 as ten.
        ztcl.value.octal_zero = !it.tcl9();
        ztcl.value.list_join_halves = it.tcl == .v8_6;
        var pos: usize = 0;
        var line: u32 = 1;
        while (true) {
            const src = try it.alloc().dupe(u8, text[pos..]);
            app.dbg.noteText(app.gpa, src, line, it.script_name);
            var p: ztcl.interp.Parser = .{ .a = it.alloc(), .src = src, .line = line };
            const s = p.parseScript(false) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.TclError => {
                    it.err.line = p.line;
                    return it.fail("{s}", .{p.message});
                },
            };
            // The stack scan reads only a margin above the frame of the
            // host, and on Windows the frame of this function keeps `s`
            // past it: a collection in a command freed the script, and
            // the next command read freed memory (ztk#1851).
            try it.gc.pins.append(it.heap.backing, @intFromPtr(s));
            defer it.gc.pins.items.len -= 1;
            var again = false;
            for (s.cmds, 0..) |*c, i| {
                var one: ztcl.interp.Script = .{ .cmds = s.cmds[i .. i + 1] };
                app.script_top = &one;
                // The collector runs only inside a scan range, as in
                // `Interp.evalTop` of the ztcl runner (ztk#1462). The range
                // holds this frame, so `src` and `s` stay live. It ends
                // before `runParked`, whose compact needs nest 0.
                it.enterHost();
                const done = evalTopCommand(it, &one);
                it.leaveHost();
                app.script_top = null;
                if (try done) return;
                if (app.loop.parked != null) {
                    const end = @intFromPtr(c.text.ptr) + c.text.len - @intFromPtr(src.ptr);
                    pos += end;
                    line += @intCast(std.mem.count(u8, src[0..end], "\n"));
                    if (!try app.loop.runParked()) return;
                    again = true;
                    break;
                }
            }
            if (!again) return;
        }
    }

    /// Runs one top-level command. Gives true when a `return` ended the script.
    fn evalTopCommand(it: *ztcl.Interp, one: *ztcl.interp.Script) ztcl.Error!bool {
        ztcl.value.precision = it.precision;
        _ = it.evalScript(one) catch |e| {
            const final: ztcl.Error = switch (e) {
                error.TclReturn => switch (it.ret_code) {
                    .ok => return true,
                    .@"error" => error.TclError,
                    .@"break", .@"continue" => it.fail("invoked \"{s}\" outside of a loop", .{@tagName(it.ret_code)}),
                    else => it.fail("command returned bad code: {d}", .{@backingInt(it.ret_code)}),
                },
                error.TclCustom => it.fail("command returned bad code: {d}", .{it.err.custom_code}),
                error.TclBreak => it.fail("invoked \"break\" outside of a loop", .{}),
                error.TclContinue => it.fail("invoked \"continue\" outside of a loop", .{}),
                else => e,
            };
            if (final == error.TclError) try it.finishError();
            return final;
        };
        return false;
    }

    /// Runs a callback script at the global level. An error goes to the
    /// background error handler.
    pub fn callback(app: *App, script: []const u8) void {
        const it = app.it;
        if (@import("childapp.zig").deleted(it)) return;
        app.hub.scripts +%= 1;
        const saved_frame = it.frame;
        const saved_ns = it.ns;
        const saved_result = it.result;
        it.frame = &it.global;
        it.ns = "";
        app.enter();
        defer {
            it.frame = saved_frame;
            it.ns = saved_ns;
            it.result = saved_result;
            app.leave();
        }
        _ = it.eval(script) catch |e| app.finishedBackgroundError(e);
    }

    /// Runs the script of a callback option with the words of `tail`
    /// after it, at the global level. A script that holds a command value
    /// of ztcl (ztcl#2395) runs as a list, so its first word keeps its
    /// command; another script runs as its text and `tail` (ztk#2247).
    pub fn callbackWith(app: *App, script: ztcl.Value, tail: []const u8) void {
        const it = app.it;
        if (@import("childapp.zig").deleted(it)) return;
        if (!it.holdsCommandValue(script)) {
            const text = it.str(script) catch return;
            const all = if (tail.len == 0) text else std.fmt.allocPrint(it.alloc(), "{s} {s}", .{ text, tail }) catch return;
            return app.callback(all);
        }
        app.hub.scripts +%= 1;
        const saved_frame = it.frame;
        const saved_ns = it.ns;
        const saved_result = it.result;
        it.frame = &it.global;
        it.ns = "";
        app.enter();
        defer {
            it.frame = saved_frame;
            it.ns = saved_ns;
            it.result = saved_result;
            app.leave();
        }
        const runList = struct {
            fn f(i: *ztcl.Interp, v: ztcl.Value, t: []const u8) ztcl.Error!void {
                var words: std.ArrayList(ztcl.Value) = .empty;
                if (v == .list) try words.appendSlice(i.alloc(), v.list.items()) else try words.append(i.alloc(), v);
                if (t.len > 0) try words.appendSlice(i.alloc(), (ztcl.Value{ .str = t }).asList(i.alloc()) catch return error.TclError);
                const sc = try i.listScript(try ztcl.value.newList(i.alloc(), words.items));
                _ = try i.evalScript(sc);
            }
        }.f;
        runList(it, script, tail) catch |e| app.finishedBackgroundError(e);
    }

    /// Reports an error of a script that no command waits for, such as a
    /// binding, a timer, or a callback, in the idle time: the script that
    /// runs now goes on first, and the errors keep their order, as in Tk.
    /// The handler of `interp bgerror` gets the message and the options
    /// dict. With no handler, `bgerror` gets the message, or the trace
    /// goes to the error output.
    pub fn backgroundError(app: *App, e: ztcl.Error) void {
        if (e != error.TclError) return;
        app.it.finishError() catch return;
        app.finishedError();
    }

    /// `backgroundError` of an error that `Interp.eval` has finished: the
    /// trace is in `errorInfo` already, and a second finish would make
    /// it the message alone. The error is in the result and `last_info`
    /// of the interpreter.
    pub fn finishedError(app: *App) void {
        // With no memory for the list, the error is reported now.
        app.queueError() catch app.reportBackground();
    }

    /// An error that waits: its text parts, owned by the App allocator.
    const Waiting = struct {
        msg: []u8,
        opts: []u8,
        info: []u8,
        code: []u8,

        fn free(e: Waiting, gpa: std.mem.Allocator) void {
            for ([_][]u8{ e.msg, e.opts, e.info, e.code }) |s| gpa.free(s);
        }
    };

    fn queueError(app: *App) !void {
        const it = app.it;
        // A deleted interpreter reports nothing.
        if (@import("childapp.zig").deleted(it)) return;
        const gpa = app.gpa;
        const msg = try gpa.dupe(u8, try it.str(it.result));
        errdefer gpa.free(msg);
        const opts = try gpa.dupe(u8, try it.str(try errorOptions(it)));
        errdefer gpa.free(opts);
        const info = try gpa.dupe(u8, try it.str(it.last_info));
        errdefer gpa.free(info);
        const code = try gpa.dupe(u8, try it.str(it.err.code));
        errdefer gpa.free(code);
        try app.bg_queue.append(gpa, .{ .msg = msg, .opts = opts, .info = info, .code = code });
        // One idle call reports all the errors that wait.
        if (app.bg_queue.items.len > 1) return;
        errdefer _ = app.bg_queue.pop();
        _ = try app.loop.addNativeIdle(reportWaiting, app);
    }

    fn reportWaiting(ctx: ?*anyopaque) void {
        const app: *App = @ptrCast(@alignCast(ctx.?));
        const it = app.it;
        const saved_result = it.result;
        app.enter();
        defer {
            it.result = saved_result;
            app.leave();
        }
        // The error stays in the list while its handler runs, so an error
        // of an event loop in the handler joins the list, and no idle call
        // enters the handler again. Tcl does the same (ztk#2514).
        while (app.bg_queue.items.len > 0) {
            const drop = app.reportFirst() catch false;
            app.bg_queue.orderedRemove(0).free(app.gpa);
            // A `break` of the handler drops the errors that wait now, and
            // not a later one.
            if (!drop) continue;
            for (app.bg_queue.items) |e| e.free(app.gpa);
            app.bg_queue.clearRetainingCapacity();
        }
    }

    /// Reports the first error of the list. Gives true when the handler
    /// gave `break`.
    fn reportFirst(app: *App) !bool {
        const it = app.it;
        const e = app.bg_queue.items[0];
        const a = it.alloc();
        if (@import("childapp.zig").deleted(it)) {
            // The handler deleted its own interpreter: Tcl calls it for
            // each error that waits, and writes the error of each call.
            const handler = it.bg_handler orelse return false;
            const prefix = it.list(.{ .str = handler }) catch return false;
            const call = try std.mem.concat(a, ztcl.Value, &.{ prefix, &.{ .{ .str = e.msg }, .{ .str = e.opts } } });
            const text = try it.str(try ztcl.value.newList(a, call));
            const cut = text.len > 150;
            app.handlerError(try std.fmt.allocPrint(a, "attempt to call eval in deleted interpreter\n    while executing\n\"{s}{s}\"", .{ if (cut) text[0..150] else text, if (cut) "..." else "" }));
            return false;
        }
        const msg = try a.dupe(u8, e.msg);
        const opts = try a.dupe(u8, e.opts);
        const info = try a.dupe(u8, e.info);
        const code = try a.dupe(u8, e.code);
        // A handler of `interp bgerror` gets them in the options only.
        if (it.bg_handler == null) {
            it.setVar("::errorInfo", .{ .str = info }) catch {};
            it.setVar("::errorCode", .{ .str = code }) catch {};
        }
        return app.callBackground(.{ .str = msg }, .{ .str = opts });
    }

    fn finishedBackgroundError(app: *App, e: ztcl.Error) void {
        if (e == error.TclError) app.finishedError();
    }

    /// Calls the handler of a finished error: `interp bgerror`, `bgerror`,
    /// or the trace on the error output.
    fn reportBackground(app: *App) void {
        _ = app.callBackground(app.it.result, errorOptions(app.it) catch return);
    }

    /// The options of the last error, in the order of `Caught.options` of ztcl.
    fn errorOptions(it: *ztcl.Interp) !ztcl.Value {
        return ztcl.value.newList(it.alloc(), &.{
            .{ .str = "-code" },       .{ .int = 1 },
            .{ .str = "-level" },      .{ .int = 0 },
            .{ .str = "-errorstack" }, it.err.last_stack,
            .{ .str = "-errorcode" },  it.err.code,
            .{ .str = "-errorinfo" },  it.last_info,
            .{ .str = "-errorline" },  .{ .int = it.err.line },
        });
    }

    /// Writes the trace of an error of a handler of `interp bgerror`.
    fn handlerError(app: *App, info: []const u8) void {
        app.writeError("error in background error handler:\n");
        app.writeError(info);
        app.writeError("\n");
    }

    /// Calls the handler. Gives true when it gave `break`, which drops the
    /// other errors.
    fn callBackground(app: *App, msg: ztcl.Value, opts: ztcl.Value) bool {
        const it = app.it;
        if (it.bg_handler) |handler| {
            const a = it.alloc();
            const prefix = it.list(.{ .str = handler }) catch return false;
            var words: std.ArrayListUnmanaged(ztcl.Value) = .empty;
            words.ensureTotalCapacity(a, prefix.len + 2) catch return false;
            words.appendSlice(a, prefix) catch return false;
            words.append(a, msg) catch return false;
            words.append(a, opts) catch return false;
            const saved_frame = it.frame;
            const saved_ns = it.ns;
            it.frame = &it.global;
            it.ns = "";
            defer {
                it.frame = saved_frame;
                it.ns = saved_ns;
            }
            if (it.callWords(words.items)) |_| return false else |err| {
                if (@import("childapp.zig").deleted(it)) return false;
                if (err != error.TclError) return err == error.TclBreak;
                it.finishError() catch return false;
                app.handlerError(it.str(it.last_info) catch return false);
                return false;
            }
        }
        // The default `bgerror` of ztk writes the trace, as the lines
        // below do, so only a command of the script, or the `tkerror` of
        // the script that the default calls, gets a call.
        if (it.findCommand("bgerror")) |c| if (!(c.impl == .native and c.impl.native == &cmdBgerror) or it.findCommand("tkerror") != null) {
            if (it.callWords(&.{ .{ .str = "bgerror" }, msg })) |_| return false else |err| {
                if (err != error.TclError) return err == error.TclBreak;
            }
            it.finishError() catch return false;
        };
        const info = it.getVarPlain("::errorInfo") catch it.result;
        const text = it.str(info) catch return false;
        app.writeError(text);
        app.writeError("\n");
        return false;
    }

    /// `bgerror message`: the default command of Tk for an error in an
    /// event handler. Tk shows a dialog. ztk writes the trace of the
    /// error to the error output when `errorInfo` is the trace of this
    /// message, and the message alone when a script calls the command
    /// with its own text. A script replaces it with `proc bgerror`, or
    /// defines `tkerror`, which this command calls as Tk does.
    pub fn cmdBgerror(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
        if (argv.len != 2) return it.wrongArgs("bgerror message");
        // A script of old Tk defines `tkerror`: it gets the error, and its
        // code is the code of bgerror, so a break drops the other errors.
        if (it.findCommand("tkerror") != null) return it.callWords(&.{ .{ .str = "tkerror" }, argv[1] });
        const app = App.of(it);
        const msg = try it.str(argv[1]);
        const info = it.str(it.getVarPlain("::errorInfo") catch ztcl.Value.empty) catch "";
        app.writeError(if (std.mem.startsWith(u8, info, msg)) info else msg);
        app.writeError("\n");
        return ztcl.Value.empty;
    }

    fn writeError(app: *App, text: []const u8) void {
        if (app.err_output) |o| o.write(o.ctx, text) else @import("sys/host.zig").writeStderr(text);
    }

    fn sweepAll(app: *App) void {
        while (app.dead.head) |w| {
            app.dead.head = w.next_dead;
            app.dead.len -= 1;
            widget.free(w);
        }
    }
};

/// The name of the app of the script `path`, as wish gives it: the last
/// name of the path, and on Windows that name with no extension. With no
/// script, `ztk`. It is `tk appname` and the title of a window with no
/// `wm title`.
pub fn nameOf(path: []const u8) []const u8 {
    const tail = std.fs.path.basename(path);
    if (tail.len == 0) return "ztk";
    if (@import("builtin").os.tag != .windows) return tail;
    const stem = tail[0 .. tail.len - std.fs.path.extension(tail).len];
    return if (stem.len == 0) tail else stem;
}

test "app: nameOf gives the name of an app of wish" {
    try std.testing.expectEqualStrings("ztk", nameOf(""));
    const want = if (@import("builtin").os.tag == .windows) "titlecheck" else "titlecheck.tcl";
    try std.testing.expectEqualStrings(want, nameOf("/tmp/titlecheck.tcl"));
    try std.testing.expectEqualStrings("tool", nameOf("bin/tool"));
}
