//! One input event, in one form for all backends. Positions are logical
//! pixels in the window. The modifier bits follow the X11 state field.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const geom = @import("geom.zig");
const Window = @import("../platform/platform.zig").Window;

pub const Mods = packed struct(u16) {
    shift: bool = false,
    lock: bool = false,
    control: bool = false,
    /// Alt
    mod1: bool = false,
    mod2: bool = false,
    mod3: bool = false,
    /// The logo key.
    mod4: bool = false,
    mod5: bool = false,
    button1: bool = false,
    button2: bool = false,
    button3: bool = false,
    button4: bool = false,
    button5: bool = false,
    _pad: u3 = 0,
};

/// The kinds of the `menu` event.
pub const MenuAction = enum {
    /// The user chose the entry. The core invokes it, as `invoke` does.
    invoke,
    /// The highlighted entry changed. The core sends `<<MenuSelect>>`. The entry is -1 for none.
    select,
    /// The menu is about to open from a bar or a cascade. The core runs
    /// `-postcommand` and calls `menuSet` when the entries changed. A
    /// backend with the menu handler of the platform calls the handler and
    /// shows the new entries. A queued event can arrive after the menu showed.
    opening,
    /// The menu closed.
    closed,
};

/// The commands of the application menu of the system (macOS) that go to the script.
/// The phases of a drag of another app over a window (ztk#62).
pub const DropPhase = enum(u8) { enter, over, leave, drop };

/// The phase of a scroll of a trackpad, from the `phase` and the
/// `momentumPhase` of an `NSEvent` (ztk#1957). `none`: a wheel, or a
/// system with no phases. `may_begin`: the fingers touch, and a running
/// momentum stops. `began`, `changed`, `ended`, `cancelled`: the fingers
/// move on the trackpad. `momentum` and `momentum_ended`: the glide of the
/// system after the fingers lift.
pub const ScrollPhase = enum(u8) { none, may_begin, began, changed, ended, cancelled, momentum, momentum_ended };

/// The kinds of the `tray` event.
/// The kind of an event of a native view.
pub const NativeEvent = enum {
    /// The action of a control: a tap on a button, a change of a switch,
    /// Return in a text field.
    action,
    /// A change of the text of a text field.
    changed,
    /// The screen left its navigation stack: the back button, a swipe
    /// from the edge, or a pop.
    closed,
};

pub const TrayAction = enum {
    /// A click of the primary button. On macOS only for a tray with no menu.
    click,
    /// A double click. On macOS only for a tray with no menu.
    double,
    /// The request for the menu: the secondary button on Windows. The
    /// backend shows the menu of a tray that has one.
    menu,
};

pub const AppCommand = enum {
    /// About: the core calls `tkAboutDialog` when the script has it.
    about,
    /// Settings: the core calls `::tk::mac::ShowPreferences` when the script has it.
    settings,
    /// Quit: the core calls `::tk::mac::Quit` when the script has it, or
    /// else closes `.` as a `close` event does.
    quit,
    /// Reopen: a click on the icon of the Dock when the app shows no
    /// window. The core calls `::tk::mac::ReopenApplication` when the
    /// script has it, or else shows `.` again when it is withdrawn.
    reopen,
};

pub const TouchPhase = enum { began, moved, ended, cancelled };

/// The steps of the life of a mobile app. `foreground` and `background`
/// come on Android and iOS. `surface_lost` and `surface_ready` come on
/// Android when the system removes the surface of the window and
/// gives a new one: the core draws each window in full after
/// `surface_ready`.
pub const Lifecycle = enum { foreground, background, surface_lost, surface_ready, low_memory, terminate };

/// The end of a share sheet: the user picked a service, or closed the
/// sheet. `shown` is for a system that gives no answer, such as Android.
pub const ShareStatus = enum { done, cancelled, shown };

pub const Event = union(enum) {
    motion: struct { window: *Window, x: f32, y: f32, mods: Mods, time_ms: u32 },
    button: struct { window: *Window, button: u8, pressed: bool, x: f32, y: f32, mods: Mods, time_ms: u32 },
    leave: struct { window: *Window },
    /// Steps of a wheel, with down and right positive. With `pixels`,
    /// logical pixels of a trackpad (#830). An event with a `phase` other
    /// than none may have no step.
    scroll: struct { window: *Window, dx: f32, dy: f32, x: f32, y: f32, mods: Mods, time_ms: u32, pixels: bool = false, phase: ScrollPhase = .none },
    key: struct {
        window: *Window,
        keysym: u32,
        keycode: u32,
        pressed: bool,
        repeat: bool,
        /// The UTF-8 that the key gives.
        text: [8]u8 = @splat(0),
        text_len: u8 = 0,
        mods: Mods,
        time_ms: u32,
    },
    /// A window gets or loses the keyboard. With `grab`, another program
    /// grabs a key or ends its grab (X11), and the person is still here.
    focus: struct { window: *Window, focused: bool, grab: bool = false },
    /// `by_bar`: the system changed the client area for its menu bar,
    /// which wrapped to more or fewer rows. The next `wm geometry` gives
    /// the window its requested size again, as in Tk.
    resize: struct { window: *Window, size: geom.Size, by_bar: bool = false },
    scale: struct { window: *Window, scale: f32 },
    close: struct { window: *Window },
    frame: struct { window: *Window, time_us: i64 },
    /// The composition text of an input method, in UTF-8, and the caret
    /// in it as a byte offset. An empty text ends the composition. The
    /// text belongs to the backend until the next `poll`.
    preedit: struct { window: *Window, text: []const u8, caret: u32 },
    /// The text that an input method gives to the widget, in UTF-8. The
    /// text belongs to the backend until the next `poll`.
    commit: struct { window: *Window, text: []const u8 },
    /// The dark mode or the accent color of the system changed. The core
    /// reads them again with `Platform.appearance`.
    appearance: struct { window: *Window },
    /// An action of the user in a native menu. `window` is the window of
    /// the menu bar or of the post. `entry` is an index into the entries of
    /// the last `menuSet` of the menu, or -1.
    menu: struct { window: *Window, menu: u32, entry: i32, action: MenuAction },
    /// An action of the user on a tray icon. `window` is the window of `trayCreate`.
    tray: struct { window: *Window, id: u32, action: TrayAction },
    /// A global shortcut of `hotkeyAdd`. It can come when the app has no focus.
    hotkey: struct { window: ?*Window = null, id: u32 },
    /// A click of a button of the thumbnail of `winThumbBar`, by its index.
    thumb: struct { window: *Window, index: u32 },
    /// A drag of another app over a window that accepts drops. `x` and `y`
    /// are in the window, and 0 for `leave`. A `drop` has the files,
    /// separated by 0, with `/` between the parts, or the text. The
    /// strings live until the next poll. `offers_files` and `offers_text`
    /// are the kinds of the source, for the target of `enter` and `over`.
    drop: struct { window: *Window, phase: DropPhase, x: f32 = 0, y: f32 = 0, files: []const u8 = "", text: []const u8 = "", offers_files: bool = true, offers_text: bool = true },
    /// A command of the application menu. It can come with no window open.
    app_command: struct { window: ?*Window = null, command: AppCommand },
    /// An event of a native view of `Platform.native` (`ztk::ios`): the
    /// handle of the view and the kind of the event. It has no window.
    native: struct { window: ?*Window = null, handle: u32, kind: NativeEvent },
    /// A finger on a touch screen (Android and iOS). `x` and `y` are
    /// logical pixels of the window, as in `motion`. `id` stays the same
    /// from `began` to `ended` or `cancelled`. The backend gives only these
    /// events for a finger, and the core makes the pointer events of the
    /// first finger (`touch.zig`).
    touch: struct { window: *Window, id: u32, phase: TouchPhase, x: f32, y: f32, pressure: f32 = 1, time_ms: u32 },
    /// A pinch of a trackpad (#2422): `scale` is the zoom since the
    /// `began` event, 1 at the start, and `x` `y` the point of the pinch.
    pinch: struct { window: *Window, phase: TouchPhase, scale: f32, x: f32, y: f32, mods: Mods, time_ms: u32 },
    /// A step of the life of the app on a phone. It has no window.
    lifecycle: struct { window: ?*Window = null, state: Lifecycle },
    /// The parts of the window under the bars of the system, a notch, or
    /// rounded corners (`safe`), and the height of the part under the soft
    /// keyboard, in logical pixels.
    insets: struct { window: *Window, safe: geom.Insets, keyboard: i32 },
    /// The input method deletes `before` characters (Unicode scalars)
    /// before the insert cursor and `after` characters after it.
    delete_surrounding: struct { window: *Window, before: u32, after: u32 },
    /// The input method moves the insert cursor by `offset` characters.
    cursor_move: struct { window: *Window, offset: i32 },
    /// The system opens a URL of a scheme of the app, or a file of one of
    /// its types, in the app (ztk#904): `text` is the URL, or the path for
    /// `file`. The backend keeps `text` until the next event. It has no
    /// window.
    open: struct { window: ?*Window = null, text: []const u8, file: bool },
    /// The answer of the share sheet of `shareShow` (ztk#903): `done` with
    /// the service that the user picked, such as `com.apple.share.Mail`,
    /// or `cancelled`. The string lives until the next poll. It has no
    /// window.
    shared: struct { window: ?*Window = null, status: ShareStatus, service: []const u8 = "" },
    /// A font that the user chose in the font panel of `fontPanel`, or
    /// the close of the panel by the user (`closed`). The size is in
    /// points. The family lives until the next poll. It has no window.
    font_panel: struct {
        window: ?*Window = null,
        closed: bool = false,
        family: []const u8 = "",
        size: u16 = 0,
        bold: bool = false,
        italic: bool = false,
        underline: bool = false,
        overstrike: bool = false,
    },

    /// The window of the event, or null for an `app_command` with no
    /// window. The pointer is never dereferenced by the caller when the
    /// window may be gone.
    pub fn window(e: Event) ?*Window {
        return switch (e) {
            inline else => |v| v.window,
        };
    }
};
