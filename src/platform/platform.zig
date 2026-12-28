//! The backend interface. A backend makes windows, gives events, tells
//! the time, and draws a scene. A `Platform` is a pointer and a table of
//! functions. The core calls a backend only through this table.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const loop = @import("../loop.zig");
const Event = event.Event;
const Target = @import("../render/thread.zig").Target;
const RenderThread = @import("../render/thread.zig").RenderThread;

pub const WindowOptions = struct {
    title: []const u8 = "",
    size: geom.Size = .{ .w = 200, .h = 200 },
    /// Null: a toplevel window. Else a popup surface next to an anchor
    /// in a parent window. Only a backend with `Platform.popups` reads it.
    popup: ?Popup = null,
    /// The window starts in the dark scheme: a backend with a title bar
    /// of the system draws it dark.
    dark: bool = false,
};

/// A popup surface: a drawn menu or a drop-down list. On Wayland it is an
/// `xdg_popup`, and on the web it is a canvas in a layer above the page.
/// The popup can extend past the edges of its parent. The backend sends
/// `close` for the popup when the system dismissed it, for example after
/// a press outside it.
pub const Popup = struct {
    parent: *Window,
    /// The rectangle in the parent, in logical pixels, that the popup goes next to.
    anchor: geom.Rect,
    /// The side of the anchor for the popup. With `below`, the top-left
    /// corner of the popup goes at the bottom-left corner of the anchor.
    /// With `right`, it goes at the top-right corner. With `above` and
    /// `left`, the popup ends at the top and the left edge of the anchor.
    /// When the screen has no room on that side, the backend flips the
    /// popup to the other side of the anchor or slides it along the edge.
    side: Side = .below,
    /// A move of the popup from its place at the anchor, in logical pixels.
    offset: geom.Point = .{},
    /// The edges of the surface outside the box of the popup, for a shadow.
    /// The anchor, the offset, and the edges of the screen place the box.
    /// On Wayland it is the window geometry of the `xdg_surface`.
    margin: geom.Insets = .{},
    /// True: the popup gets the pointer and the keys of the program until it closes.
    grab: bool = true,

    pub const Side = enum { below, above, right, left };
};

/// The id of one native menu. The core gives each `menu` widget one id.
/// 0 is no menu.
pub const MenuId = u32;

/// One entry of a native menu. The strings are valid only during the call
/// that gives them: the backend copies what it keeps.
pub const MenuEntry = struct {
    kind: Kind = .command,
    /// UTF-8. Empty for a separator.
    label: []const u8 = "",
    /// The text of `-accelerator`, for example "Ctrl+O". The backend shows
    /// it at the right of the label. In Tk an accelerator only shows: a
    /// binding of the script handles the key. So the backend gives the key
    /// to the core as a `key` event and does not invoke the entry from it.
    accelerator: []const u8 = "",
    /// The character index in `label` of the underlined letter (`-underline`), or -1.
    underline: i32 = -1,
    enabled: bool = true,
    /// The indicator of a check or radio entry is on.
    selected: bool = false,
    /// The submenu of a cascade, or 0.
    submenu: MenuId = 0,
    /// The entry starts a new column (`-columnbreak`).
    column_break: bool = false,

    pub const Kind = enum { command, cascade, checkbutton, radiobutton, separator };
};

/// The entries of one native menu. The tearoff entry of Tk is not in the list.
pub const Menu = struct {
    id: MenuId,
    /// The title of the menu: the label of its cascade in a menu bar.
    title: []const u8 = "",
    /// The special place of the menu in a menu bar. The core sets it from
    /// the path name, as Tk on macOS does: a cascade `.apple` of the bar
    /// is `app`, `.help` is `help`, and `.window` is `window`. A backend
    /// without such menus ignores it.
    role: Role = .none,
    entries: []const MenuEntry,

    pub const Role = enum {
        none,
        /// The entries go at the top of the application menu (macOS).
        app,
        /// The Help menu of the system.
        help,
        /// The Window menu of the system.
        window,
    };
};

/// A function of the core that a backend calls on the UI thread, inside
/// its menu loop, for the actions `opening` and `select` of a native menu.
/// For `opening` the core runs `-postcommand` and calls `menuSet` before
/// the call returns, so the menu shows its new entries. For `select` the
/// core sends `<<MenuSelect>>` before the call returns. `entry` has the
/// meaning of the `menu` event. The backend queues `invoke` and `closed`
/// as `menu` events.
pub const MenuHandler = struct {
    ctx: ?*anyopaque,
    call: *const fn (ctx: ?*anyopaque, id: MenuId, entry: i32, action: event.MenuAction) void,
};

/// The function of `setLiveResize`: lays out and draws `w` at `size` now.
/// `tick`, for a backend whose live resize runs in a modal loop of the
/// system (Win32): runs the work that other threads posted, such as a new
/// frame of a web view, and draws `w` when it changed. The backend calls
/// it from a timer of the modal loop, so the window changes while the
/// mouse stays still too.
pub const LiveResize = struct {
    ctx: *anyopaque,
    call: *const fn (ctx: *anyopaque, w: *Window, size: geom.Size) void,
    tick: ?*const fn (ctx: *anyopaque, w: *Window) void = null,
};

/// One accessible node of a window, for the screen readers of the system
/// (`a11y.zig`): the window itself, or a widget with a role. The strings
/// are valid only during the call of `AccessTree`.
/// How a screen reader speaks a change of the text of a live region, or
/// a text of `ztk::announce`: not at all, after what it says now, or at
/// once (`aria-live` of the web).
pub const Politeness = enum { off, polite, assertive };

pub const AccessNode = struct {
    /// A number that stays the same while the widget lives.
    id: u64,
    /// The role of the widget class, such as `button` or `check box`.
    role: []const u8,
    name: []const u8,
    /// More words about the widget (`ztk::accessible -description`).
    description: []const u8 = "",
    /// The rectangle in logical pixels of the window.
    rect: geom.Rect,
    /// The index of the parent in the list, or null for the window.
    parent: ?u32,
    disabled: bool = false,
    selected: bool = false,
    focused: bool = false,
    /// A live region: a change of its name is spoken (`a11y.liveOf`).
    live: Politeness = .off,
    /// The number of a scale, a progress bar, or a spinbox.
    range: ?AccessRange = null,
    /// The kind of the text of a field, or null for a node with no text.
    text: ?AccessField = null,
    /// Only for the window: a dialog, whose text a reader says at once.
    dialog: bool = false,
    /// Only for the window: withdrawn, so a reader does not see it.
    hidden: bool = false,
};

/// A field with a text: a person cannot change it, or it has a password.
pub const AccessField = struct { read_only: bool = false, password: bool = false };

/// The number of an accessible node, with its ends and its step.
pub const AccessRange = struct { now: f64, min: f64, max: f64, step: f64 = 0 };

/// The text value of an accessible node. The text of a password field
/// (an entry with `-show`) is empty, so a screen reader does not read it.
pub const AccessValue = struct {
    text: []u8,
    read_only: bool = false,
    password: bool = false,
};

/// The caret and the selection of an accessible text. Each place is a
/// count of characters (code points) from the start. Of a password field,
/// all the numbers are 0.
pub const AccessEdit = struct {
    chars: u32 = 0,
    caret: u32 = 0,
    /// The selection is [first, last). Two equal numbers: none.
    first: u32 = 0,
    last: u32 = 0,
    read_only: bool = false,
    password: bool = false,
};

/// The part of a text that a reader asks for: the characters from a place
/// to another one, or the character, the word, the line, or the paragraph
/// at a place.
/// `word_end` and `sentence_end` go from the end of the part before to the
/// end of their own part, so the space before it is in them.
pub const AccessUnit = enum { range, char, word, word_end, sentence, sentence_end, line, paragraph };

/// A part of an accessible text, and its place in characters.
pub const AccessSpan = struct { text: []u8, start: u32, end: u32 };

/// The function of `setAccessTree`: adds the nodes of `w` to `out`, the
/// window first. The list is in memory of `gpa`.
pub const AccessTree = struct {
    ctx: *anyopaque,
    call: *const fn (ctx: *anyopaque, w: *Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(AccessNode)) void,
    /// The node of the window `w` alone, with no walk of its widgets.
    /// Null for a window that has no toplevel yet, or no more.
    root: ?*const fn (ctx: *anyopaque, w: *Window) ?AccessNode = null,
    /// Does the main action of the node `id` of `w`: the press of a
    /// button, a check box, a radio button, or a line of a menu. False when the window has
    /// no such node or the node has no action.
    act: ?*const fn (ctx: *anyopaque, w: *Window, id: u64) bool = null,
    /// The text value of the node `id` of `w`, in memory of `gpa`: the
    /// text of an entry, a combobox, or a spinbox. Null when the window
    /// has no such node or the node has no value.
    value: ?*const fn (ctx: *anyopaque, w: *Window, id: u64, gpa: std.mem.Allocator) ?AccessValue = null,
    /// The caret and the selection of the text of the node, or null for a
    /// node with no text. It runs no script and copies no text.
    edit: ?*const fn (ctx: *anyopaque, w: *Window, id: u64) ?AccessEdit = null,
    /// The part `unit` at `at` of the text of the node, in memory of `gpa`.
    /// Only `range` uses `end`.
    span: ?*const fn (ctx: *anyopaque, w: *Window, id: u64, unit: AccessUnit, at: u32, end: u32, gpa: std.mem.Allocator) ?AccessSpan = null,
    /// Sets the text value of the node. False for a node with no value
    /// and for a node that does not take a change.
    set_value: ?*const fn (ctx: *anyopaque, w: *Window, id: u64, text: []const u8) bool = null,
};

/// The word of the property `image` of a native image view (ztk#919):
/// the width, the height, and the density of a photo, each a u32 in
/// little endian, then its RGBA pixels, rows from the top, with straight
/// alpha. `ztk::ios::_view set H image PHOTO` gets the word from the
/// photo of that name (`native/command.zig`), so each backend makes its
/// image from the pixels with no decoder. An empty word clears the image.
pub const NativeImage = struct {
    width: u32,
    height: u32,
    density: u32,
    pixels: []const u8,

    pub const header = 12;

    /// The image of a word, or null for an empty or a bad word.
    pub fn parse(word: []const u8) ?NativeImage {
        if (word.len < header) return null;
        const w = std.mem.readInt(u32, word[0..4], .little);
        const h = std.mem.readInt(u32, word[4..8], .little);
        const d = std.mem.readInt(u32, word[8..12], .little);
        if (w == 0 or h == 0 or d == 0) return null;
        if (word.len - header != @as(u64, w) * h * 4) return null;
        return .{ .width = w, .height = h, .density = d, .pixels = word[header..] };
    }

    /// The word of `pixels` with the size and the density. The caller
    /// frees it.
    pub fn encode(gpa: std.mem.Allocator, w: u32, h: u32, density: u32, pixels: []const u8) ![]u8 {
        const word = try gpa.alloc(u8, header + pixels.len);
        std.mem.writeInt(u32, word[0..4], w, .little);
        std.mem.writeInt(u32, word[4..8], h, .little);
        std.mem.writeInt(u32, word[8..12], density, .little);
        @memcpy(word[header..], pixels);
        return word;
    }
};

/// A question of a native view to the script (`Platform.nativeQuery`).
/// `args` are the words of the question, such as `{rows 0}`. The answer
/// goes to `out` with `gpa`. False: the script gave an error, which went
/// to `bgerror`, and the view uses its default.
pub const NativeQuery = struct {
    f: *const fn (ctx: *anyopaque, gpa: std.mem.Allocator, handle: u32, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool,
    ctx: *anyopaque,
};

/// The id of one tray icon. 0 is no tray.
pub const TrayId = u32;

/// The icon of a tray: RGBA, 8 bits, straight alpha, rows from the top.
/// The pixels are valid only during the call that gives them.
pub const TrayIcon = struct { width: u32, height: u32, pixels: []const u8 };

/// The data of a drag out of a window to other apps (`ztk::dnd drag`).
/// The strings are UTF-8 and are valid only during the call.
pub const DragData = struct {
    /// The full paths of files, with `/` between the parts.
    files: []const []const u8 = &.{},
    text: []const u8 = "",
    /// The target may move the files as well as copy them.
    allow_move: bool = false,
    /// The drag picture for the drag of the system, or null for the
    /// picture of the platform (ztk#736).
    image: ?DragImage = null,
    /// Runs the event loop of the core during the drag. A backend with
    /// its own modal loop does not use it.
    pump: ?DragPump = null,
};

/// One pass of the event loop of the core, which can wait. False when the
/// loop cannot go on: the drag ends with no action. A script can run in
/// it, so the window of the drag can be gone after the call.
pub const DragPump = struct {
    ctx: *anyopaque,
    call: *const fn (ctx: *anyopaque) bool,
};

/// The picture of a drag of the system: the dragged items as the core
/// draws them (`dnd.zig`), at the scale of the screen. A backend gives it
/// to the drag API of the platform: `NSDraggingItem` on macOS,
/// `IDragSourceHelper` on Windows, `View.DragShadowBuilder` on Android.
pub const DragImage = struct {
    /// In device pixels.
    width: u32,
    height: u32,
    /// Premultiplied BGRA, 8 bits each, rows from the top, `width * 4`
    /// bytes a row. The memory belongs to the caller for the time of
    /// `dragStart`.
    pixels: []const u8,
    /// The point of the picture under the pointer, in device pixels.
    hot_x: i32,
    hot_y: i32,
    /// Device pixels for one logical pixel.
    scale: f32,
};

/// The answer of the target of a drag.
pub const DragAction = enum { none, copy, move };
/// The kinds of data that a window accepts from the drops of other apps.
/// The items of a share sheet. An empty string is no item. `file` is a
/// full host path.
pub const ShareItems = struct {
    text: []const u8 = "",
    url: []const u8 = "",
    file: []const u8 = "",
};

/// The start of a share sheet: shown, refused by the system, or refused
/// because the backend cannot share a file.
pub const ShareResult = enum { ok, failed, no_file };

pub const DropTypes = packed struct(u8) {
    files: bool = false,
    text: bool = false,
    _pad: u6 = 0,

    pub fn any(t: DropTypes) bool {
        return t.files or t.text;
    }
};

/// The function of `setDropTest`: the types of the widget that gets a
/// drop of `offer` at the point `x`, `y` of `w`, in logical pixels, or no
/// type when no widget there accepts one. It changes no state, so a
/// backend can call it while it reads its events.
pub const DropTest = struct {
    ctx: *anyopaque,
    call: *const fn (ctx: *anyopaque, w: *Window, x: f32, y: f32, offer: DropTypes) DropTypes,
};

/// The options of a native file dialog. The strings are UTF-8 and are
/// valid only during the call.
/// The kinds of the native file dialogs of a backend.
pub const FileDialogKinds = struct { open: bool = true, save: bool = true, folder: bool = true };

pub const FileDialog = struct {
    kind: Kind,
    /// The window that owns the dialog, or null.
    parent: ?*Window = null,
    title: []const u8 = "",
    /// The folder that the dialog shows first, and the first file name.
    initial_dir: []const u8 = "",
    initial_file: []const u8 = "",
    /// The filters of `-filetypes`, in order.
    filters: []const Filter = &.{},
    /// The extension that a save adds to a name with none, with no dot.
    default_ext: []const u8 = "",
    /// An open of more than one file.
    multiple: bool = false,
    /// A save asks before it replaces a file.
    confirm_overwrite: bool = true,

    pub const Kind = enum { open, save, folder };
    /// A filter: its name, and its patterns such as `*.txt`.
    pub const Filter = struct { name: []const u8, patterns: []const []const u8 };
};

/// The options of a native message box. The strings are UTF-8 and are
/// valid only during the call.
pub const MessageBox = struct {
    /// The window that owns the box, or null.
    parent: ?*Window = null,
    title: []const u8 = "",
    message: []const u8 = "",
    detail: []const u8 = "",
    icon: Icon = .info,
    buttons: Buttons = .ok,
    /// The button of the Return key.
    default: Button = .ok,

    pub const Icon = enum { @"error", info, question, warning };
    pub const Buttons = enum { abortretryignore, ok, okcancel, retrycancel, yesno, yesnocancel };
    pub const Button = enum {
        abort,
        retry,
        ignore,
        ok,
        cancel,
        no,
        yes,

        /// The title of the button in English, for the message boxes
        /// of macOS and iOS.
        pub fn label(b: Button) []const u8 {
            return switch (b) {
                .abort => "Abort",
                .retry => "Retry",
                .ignore => "Ignore",
                .ok => "OK",
                .cancel => "Cancel",
                .no => "No",
                .yes => "Yes",
            };
        }
    };
};

/// A task of the jump list of the app on Windows (`ztk::win::jumplist`):
/// this program with `args`. The strings are UTF-8 and are valid only
/// during the call.
pub const JumpTask = struct {
    title: []const u8,
    args: []const u8 = "",
    description: []const u8 = "",
    /// A file with the icon, and the index of the icon in it.
    icon: []const u8 = "",
    icon_index: i32 = 0,
};

/// A button of the thumbnail of the taskbar button of a window on Windows
/// (`ztk::win::thumbbar`). The tooltip is UTF-8 and is valid only during
/// the call.
pub const max_thumb_buttons = 7;
pub const ThumbButton = struct {
    icon: TrayIcon,
    tooltip: []const u8 = "",
    enabled: bool = true,
};
/// The system backdrop of a window on Windows 11 (`ztk::win::backdrop`),
/// in the order of DWM_SYSTEMBACKDROP_TYPE.
pub const Backdrop = enum(u32) { auto = 0, none = 1, mica = 2, acrylic = 3, tabbed = 4 };
/// A file extension that this program opens, for `ztk::win::fileassoc`.
/// The strings are UTF-8 and are valid only during the call.
pub const FileAssoc = struct {
    /// The extension with its dot, such as `.note`.
    ext: []const u8,
    /// The name of the file type, or empty for `EXT file`.
    name: []const u8 = "",
    /// The arguments of this program before the path of the file.
    args: []const u8 = "",
    /// A file with the icon, and the index of the icon in it. With no
    /// file, the icon is the first icon of this program.
    icon: []const u8 = "",
    icon_index: i32 = 0,
};
/// The state of a window that `wm attributes` sets (ztk#68).
pub const WindowState = struct {
    /// The window covers its monitor with no frame.
    fullscreen: bool = false,
    /// The window stays above the windows that are not topmost.
    topmost: bool = false,
    /// The window is maximized: it covers the work area of its monitor.
    zoomed: bool = false,
    /// The window has no frame of the system (`wm overrideredirect`).
    override: bool = false,
};
/// The frame of a window that the core draws: a title bar and the edges
/// for a resize (`titlebar.zig`). A backend gives it for a window with no
/// frame of the system, as on a Wayland compositor without server-side
/// decorations.
pub const Decorations = struct {
    /// True: the core draws the title bar and handles the edges.
    client: bool = false,
    maximized: bool = false,
    fullscreen: bool = false,
    /// The window has the keyboard focus of the compositor.
    active: bool = true,
    /// The window is on an edge of a tiled layout: no resize at the edges.
    tiled: bool = false,
    /// The compositor stopped showing the window (xdg-shell 6): no frame and no paint.
    suspended: bool = false,
    /// The window actions that the compositor supports (xdg-shell 5).
    caps: WmCaps = .{},
};
/// The window actions of `xdg_toplevel.wm_capabilities`. A compositor
/// before xdg-shell 5 sends none, and then each action counts as there.
pub const WmCaps = packed struct(u4) {
    window_menu: bool = true,
    maximize: bool = true,
    fullscreen: bool = true,
    minimize: bool = true,
};
/// The action of a click on the drawn title bar, from the settings of
/// the desktop (`action-double-click-titlebar` and the others of GNOME).
pub const TitlebarAction = enum { none, toggle_maximize, minimize, menu };

/// The title bar settings of the desktop. The defaults are the bar of
/// ztk with no such settings: the buttons at the right, a double click
/// that toggles the maximized state, and button 3 for the window menu.
pub const TitlebarPrefs = struct {
    /// The `button-layout` text of GNOME (`left:right`); empty: the default.
    button_layout: Text = .{},
    /// The `titlebar-font` text of GNOME (a Pango name); empty: the style font.
    font: Text = .{},
    double_click: TitlebarAction = .toggle_maximize,
    middle_click: TitlebarAction = .none,
    right_click: TitlebarAction = .menu,
    /// The longest time between the presses of a double click.
    double_click_ms: u32 = 400,

    /// A short text in place, cut at the size of the buffer.
    pub const Text = struct {
        buf: [96]u8 = undefined,
        len: u8 = 0,

        pub fn get(x: *const Text) []const u8 {
            return x.buf[0..x.len];
        }
        pub fn set(x: *Text, s: []const u8) void {
            const n = @min(s.len, x.buf.len);
            @memcpy(x.buf[0..n], s[0..n]);
            x.len = @intCast(n);
        }
    };
};
/// The edges of a resize from the frame that the core draws. The bits
/// are the values of `xdg_toplevel.resize_edge`.
pub const Edges = packed struct(u4) {
    top: bool = false,
    bottom: bool = false,
    left: bool = false,
    right: bool = false,

    pub fn any(e: Edges) bool {
        return @as(u4, @bitCast(e)) != 0;
    }
};
/// A request of the title bar that the core draws to the compositor.
/// `move` and `resize` start an interactive move or resize with the
/// pointer press of the event. `menu` shows the window menu of the
/// compositor at a point of the window.
/// A misspelled word of a text: its start and its length in UTF-8 bytes.
pub const SpellRange = struct { start: u32, len: u32 };

pub const WindowAction = union(enum) {
    move,
    resize: Edges,
    maximize,
    unmaximize,
    minimize,
    menu: geom.Point,
};
/// The options of a native color dialog. The title is UTF-8 and is valid
/// only during the call.
pub const ColorDialog = struct {
    /// The window that owns the dialog, or null.
    parent: ?*Window = null,
    title: []const u8 = "",
    /// The color that the dialog shows first.
    initial: geom.Color = .{ .r = 128, .g = 128, .b = 128 },
};
/// The options of a native font dialog.
pub const FontDialog = struct {
    /// The window that owns the dialog, or null.
    parent: ?*Window = null,
    title: []const u8 = "",
    /// The font that the dialog shows first.
    initial: FontChoice = .{},
};
/// A font of a font dialog, with its size in points. The family of an
/// answer is in memory of the allocator of the call.
pub const FontChoice = struct {
    family: []const u8 = "",
    size: u16 = 10,
    bold: bool = false,
    italic: bool = false,
    underline: bool = false,
    overstrike: bool = false,
};
/// The answer of a file dialog, in memory of the allocator of the call.
pub const FileDialogResult = struct {
    /// The paths in UTF-8 with `/` between the parts.
    paths: [][]u8,
    /// The index of the filter that was chosen, or null.
    filter: ?u32 = null,

    pub fn deinit(r: FileDialogResult, gpa: std.mem.Allocator) void {
        for (r.paths) |p| gpa.free(p);
        gpa.free(r.paths);
    }
};
/// The id of one global shortcut. 0 is no shortcut.
pub const HotkeyId = u32;

/// The state of the taskbar or dock button of a window (ztk#61).
/// The web build (wasm): a browser has no tray and no global shortcut.
const web = @import("builtin").cpu.arch.isWasm();

pub const Taskbar = struct {
    progress: Progress = .none,
    /// From 0 to 1, for `normal`, `paused`, and `failed`.
    value: f32 = 0,
    /// The count of the badge. 0 is no badge.
    badge: u32 = 0,

    pub const Progress = enum { none, normal, indeterminate, paused, failed };
};

/// The tabbing mode of a macOS window: `automatic` follows the setting of
/// the system, `preferred` opens new windows as tabs, and `disallowed`
/// gives the window no tab bar.
pub const Tabbing = enum { automatic, preferred, disallowed };

/// The title bar of a window of macOS (`ztk::mac::titlebar`, ztk#1073).
pub const Titlebar = struct {
    /// The `toolbarStyle` of the window, in the order of NSWindowToolbarStyle.
    pub const Style = enum(u3) { automatic, expanded, preference, unified, compact };
    style: Style = .automatic,
    /// The title bar shows the content under it (`titlebarAppearsTransparent`).
    transparent: bool = false,
    /// The content fills the window under the title bar
    /// (NSWindowStyleMaskFullSizeContentView).
    fullsize: bool = false,
    /// The title shows (`titleVisibility`).
    title: bool = true,
};

/// The widgets in the title bar of a window (`ztk::titlebar`): the height
/// that the content asks for, and the boxes of the widgets in it, in
/// logical pixels of the window. A press on the bar outside the boxes
/// moves the window, and a double click there does what the system does.
pub const TitlebarArea = struct {
    /// The height that the widgets ask for. A negative height gives the
    /// bar back to the system.
    height: f32,
    holes: []const geom.Rect = &.{},
};

/// The room of the widgets in the title bar: the height of the bar, at
/// least the height of the title bar of the system, and the room that the
/// parts of the system keep at the left and the right, such as the window
/// buttons of macOS, in logical pixels.
pub const TitlebarSlots = struct {
    height: f32 = 0,
    left: f32 = 0,
    right: f32 = 0,
    /// The parts of the system show under the content, as the buttons of
    /// the caption that DWM draws on Windows: the core leaves their room
    /// at the left and the right of the bar clear.
    clear: bool = false,
};

/// The orientations of the screen that a phone can keep.
pub const Orientation = enum { any, landscape, portrait };

/// The appearance of the system.
pub const Appearance = struct {
    dark: bool,
    /// The accent color, when the system has one.
    accent: ?geom.Color = null,
    /// The size of text that the user chose, as a factor: the font scale
    /// of Android, Dynamic Type of iOS. The core scales the named fonts
    /// and the root font size of the styles with it.
    font_scale: f32 = 1,
    /// The scroll bars of the system always show (the legacy scrollers of
    /// macOS, the setting "Show scroll bars: Always"), in place of overlay
    /// scroll bars that show while a view scrolls.
    legacy_scrollbars: bool = false,
    /// More contrast: Increase contrast of macOS, the high contrast trait
    /// of iOS (Darker colors). CSS gives it as `prefers-contrast: more`.
    more_contrast: bool = false,
    /// Reduce transparency: `prefers-reduced-transparency: reduce`.
    less_transparency: bool = false,
    /// The colors of a contrast theme of Windows, while one is on. The
    /// core gives them to the styles as `--system-canvas` and the other
    /// variables that the system colors of CSS name.
    contrast_colors: ?ContrastColors = null,
    /// The settings above that the backend reads from the system, for
    /// `ztk::has`. A setting that it does not read stays at its default.
    reads: Reads = .{},

    pub const ContrastColors = struct {
        canvas: geom.Color,
        canvas_text: geom.Color,
        highlight: geom.Color,
        highlight_text: geom.Color,
        link_text: geom.Color,
        gray_text: geom.Color,
        button_face: geom.Color,
        button_text: geom.Color,
    };

    pub const Reads = packed struct {
        contrast: bool = false,
        transparency: bool = false,
        text_scale: bool = false,
    };
};

/// The pointer shapes, with the names of the CSS `cursor` property.
/// web/ztk.js has the CSS names of the shapes in this order.
pub const Cursor = enum {
    default,
    pointer,
    text,
    wait,
    progress,
    crosshair,
    move,
    not_allowed,
    help,
    grab,
    grabbing,
    ew_resize,
    ns_resize,
    nwse_resize,
    nesw_resize,
    /// No pointer: the Tk name `none` and the CSS name `none`. Each
    /// backend hides the pointer over the window, as Tk does.
    none,

    /// The shape of a CSS name. A name with no shape gives `default`.
    pub fn fromCss(name: []const u8) Cursor {
        var buf: [16]u8 = undefined;
        if (name.len > buf.len) return .default;
        for (name, 0..) |ch, i| buf[i] = if (ch == '-') '_' else ch;
        return std.meta.stringToEnum(Cursor, buf[0..name.len]) orelse .default;
    }

    /// The shape of a cursor name of Tk (the X cursor font), or null
    /// for a name with no shape here.
    pub fn fromTk(name: []const u8) ?Cursor {
        const map = [_]struct { []const u8, Cursor }{
            .{ "arrow", .default },                .{ "left_ptr", .default },               .{ "top_left_arrow", .default },
            .{ "xterm", .text },                   .{ "hand1", .pointer },                  .{ "hand2", .pointer },
            .{ "watch", .wait },                   .{ "crosshair", .crosshair },            .{ "cross", .crosshair },
            .{ "tcross", .crosshair },             .{ "fleur", .move },                     .{ "question_arrow", .help },
            .{ "sb_h_double_arrow", .ew_resize },  .{ "sb_v_double_arrow", .ns_resize },    .{ "X_cursor", .not_allowed },
            .{ "size_we", .ew_resize },            .{ "size_ns", .ns_resize },              .{ "size_nw_se", .nwse_resize },
            .{ "size_ne_sw", .nesw_resize },       .{ "size", .move },
            // The sides and the corners of the X cursor font, and the names
            // of Tk on macOS.
                                 .{ "no", .not_allowed },
            .{ "circle", .not_allowed },           .{ "notallowed", .not_allowed },         .{ "left_side", .ew_resize },
            .{ "right_side", .ew_resize },         .{ "top_side", .ns_resize },             .{ "bottom_side", .ns_resize },
            .{ "double_arrow", .ns_resize },       .{ "top_left_corner", .nwse_resize },    .{ "bottom_right_corner", .nwse_resize },
            .{ "top_right_corner", .nesw_resize }, .{ "bottom_left_corner", .nesw_resize }, .{ "ibeam", .text },
            .{ "pointinghand", .pointer },         .{ "openhand", .grab },                  .{ "closedhand", .grabbing },
            .{ "resizeleftright", .ew_resize },    .{ "resizeupdown", .ns_resize },         .{ "spinning", .wait },
            .{ "none", .none },
        };
        for (map) |m| if (std.mem.eql(u8, m[0], name)) return m[1];
        return null;
    }
};

/// The host of a window that has no window of the system: the window of
/// the app of a child interpreter in a frame of another app (`guest.zig`).
pub const Guest = struct {
    ctx: *anyopaque,
    /// The window that shows the guest, and the place of the guest in it.
    /// Null when the frame is gone.
    host: *const fn (ctx: *anyopaque) ?Host,
    /// Asks for a frame.
    frame: *const fn (ctx: *anyopaque) void,

    pub const Host = struct { win: *Window, at: geom.Point };
};

pub const Window = struct {
    /// Null: the backend made the window. Else no function of the backend
    /// gets it: the functions of `Platform` take the window of the host, or
    /// do nothing.
    guest: ?Guest = null,
    /// Logical pixels.
    size: geom.Size,
    scale: f32 = 1,
    /// The pixels of the window at one size in logical pixels, for a
    /// backend whose window keeps its pixels at each zoom (the canvas of a
    /// page). The size of a zoom rounds, so the size times the scale can
    /// be a few pixels more or less. A frame for that size has these
    /// pixels (`framePixels`): its last pixels are cut, or they show the
    /// background of the toplevel. Null: a frame has the size times the
    /// scale.
    pixels: ?Pixels = null,
    /// The toplevel widget.
    user: ?*anyopaque = null,
    /// The data of the backend.
    impl: ?*anyopaque = null,
    /// For a popup: the place of the top-left corner of its surface (with
    /// the margin) in the surface of its parent window, in logical pixels. The backend sets it, and sends `resize` when the
    /// place changes after a flip or a slide. For a toplevel of the web
    /// build other than ".": its place in the window of "." (`web.zig`).
    pos: geom.Point = .{},
    /// The render thread of the window, for the pointer positions that the
    /// backend gives it from any thread. Null when the window has none.
    render: std.atomic.Value(?*RenderThread) = .init(null),

    pub const Pixels = struct { size: geom.Size, px: [2]u32 };

    /// The pixels of a frame for a toplevel of the size `size`: `px`, its
    /// size times the scale, or the pixels that the window keeps for
    /// that size (`pixels`).
    pub fn framePixels(w: *const Window, size: geom.Size, px: [2]u32) [2]u32 {
        const p = w.pixels orelse return px;
        return if (p.size.w == size.w and p.size.h == size.h) p.px else px;
    }

    /// The window of the backend that shows this one, and the place of
    /// this one in it. Null when the host of a guest is gone.
    pub fn onHost(w: *Window) ?Guest.Host {
        var h: Guest.Host = .{ .win = w, .at = .{} };
        while (h.win.guest) |g| {
            const next = g.host(g.ctx) orelse return null;
            h = .{ .win = next.win, .at = h.at.offset(next.at.x, next.at.y) };
        }
        return h;
    }

    /// Gives a pointer position to the render thread of the window.
    pub fn feedPointer(w: *Window, x: f32, y: f32) void {
        if (w.render.load(.acquire)) |r| r.pointer(x, y);
    }
};

pub const Platform = struct {
    ptr: *anyopaque,
    vtable: *const VTable,
    /// True for a backend that can give events by itself (a display).
    /// A wait on such a backend can end. A wait on the headless backend
    /// with no timer cannot.
    live: bool = false,
    /// True for a backend with a touch screen (Android, iOS, and a browser
    /// on a touch device): `tk touchscreen`.
    touch: bool = false,
    /// False when the backend gives a finger only as the pointer and
    /// button 1, with no `<<TouchBegan>>` (a browser). `ztk::game` then
    /// reads the buttons on a touch screen too.
    finger_events: bool = true,
    /// The folder for the data of the app (`tk appdata`): a writable folder
    /// that the file commands reach. Empty: the current folder.
    app_data: []const u8 = "",
    /// The documents folder of the user on a phone (`tk documents`): on
    /// iOS the folder `Documents` of the container, which the Files app
    /// shows when the bundle has `--documents`. Empty: the folder of the
    /// desktop, or none.
    documents: []const u8 = "",
    /// True when the target can draw on a thread other than the UI thread.
    thread_safe_draw: bool = false,
    /// True when the backend shows native menus: the menu functions of
    /// the table. Else the core draws each menu as Tk does on X11.
    native_menus: bool = false,
    /// True when the list of a ttk::combobox is a native menu (Android):
    /// the core posts a menu of radio entries, one for each value, in
    /// place of its drawn list. Only with native menus.
    native_lists: bool = false,
    /// True when the input method of the system shows a keyboard of its
    /// own for a text field with the focus of a touch (the touch keyboard
    /// of Windows and TSF): the core gives no text input to the backend
    /// while the keyboard of ztk shows (#2433).
    system_soft_keyboard: bool = false,
    /// The namespace of the native views of the fake backend of a test
    /// (`headless_native.zig`): `ios` or `android`. Empty on a phone,
    /// whose target gives the namespace, and on a desktop.
    fake_native: []const u8 = "",
    /// True when the backend shows the menu of a tray natively and the
    /// core draws the other menus. The core then sends only the menus of
    /// the trays, and their cascades, with `menuSet`.
    tray_menus: bool = false,
    /// True when `createWindow` makes a popup surface for `WindowOptions.popup`.
    /// Else the core draws a popup inside its parent window.
    popups: bool = false,
    /// True: with `popups`, the list of a combobox and a tooltip also go
    /// in popup surfaces (`popover.zig`), so they can extend past the
    /// window. The web build sets it. Else the toplevel paints them.
    popovers: bool = false,
    /// False: the system draws the shadow and the corners of a popup of
    /// `popovers`, and its backdrop fills the whole window, so the core
    /// gives the popup no margin (Windows, #2414).
    popover_margin: bool = true,
    /// The kinds of `fileDialog` of the backend. The core draws the
    /// others (`filedialog.zig`).
    file_dialogs: FileDialogKinds = .{},

    /// The places on the screen of the top left corners of a window, in
    /// pixels from the top left of the main screen: the frame with the
    /// title bar of the system, for `wm geometry`, and the client area,
    /// for `winfo rootx` and `rooty`.
    pub const WindowPlace = struct { frame: geom.Point, client: geom.Point };

    pub const VTable = struct {
        /// The name of the backend, as `ztk::platform` gives it: wayland,
        /// x11, windows, macos, ios, android, web, direct, or headless.
        name: []const u8 = "",
        deinit: *const fn (ptr: *anyopaque) void,
        createWindow: *const fn (ptr: *anyopaque, opts: WindowOptions) anyerror!*Window,
        destroyWindow: *const fn (ptr: *anyopaque, w: *Window) void,
        setTitle: *const fn (ptr: *anyopaque, w: *Window, title: []const u8) void,
        /// Asks for a size. The backend answers with a `resize` event.
        requestSize: *const fn (ptr: *anyopaque, w: *Window, size: geom.Size) void,
        setMinSize: *const fn (ptr: *anyopaque, w: *Window, size: geom.Size) void,
        /// The largest size of the window frame; 0 in a dimension is no limit.
        /// Null: the backend keeps no largest size.
        setMaxSize: ?*const fn (ptr: *anyopaque, w: *Window, size: geom.Size) void = null,
        /// Asks for one `frame` event at the next display refresh.
        requestFrame: *const fn (ptr: *anyopaque, w: *Window) void,
        /// A pass that does not wait, such as `update`: a backend that
        /// paces its frames gives the frames that wait at once.
        framesNow: ?*const fn (ptr: *anyopaque) void = null,
        /// Blocks until an event exists or the time passed. Null: no limit.
        wait: *const fn (ptr: *anyopaque, timeout_us: ?i64) void,
        /// Ends the current or the next `wait` from any thread (#827): the
        /// message hook of ztcl calls it on the thread that sends. It only
        /// signals, and many calls before a wait give one wake. Null when
        /// the backend has none: the core then ends each wait for threads
        /// after 5 ms.
        wake: ?*const fn (ptr: *anyopaque) void = null,
        /// Moves the pending events to `out`.
        poll: *const fn (ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void,
        nowUs: *const fn (ptr: *anyopaque) i64,
        /// The target that draws and shows one frame of the window. The
        /// render thread calls it.
        target: *const fn (ptr: *anyopaque, w: *Window) Target,
        /// Sets the clock. Only a backend with a manual clock has it.
        setTimeUs: ?*const fn (ptr: *anyopaque, us: i64) void = null,
        /// False when the clock stands until a script or a test moves it.
        /// Null: the clock runs by itself.
        clockRuns: ?*const fn (ptr: *anyopaque) bool = null,
        /// The clock of the timers of the loop, when it differs from
        /// `nowUs` after `setTimeUs` (ztk#2360). Null: the timers use
        /// `nowUs`.
        timerUs: ?*const fn (ptr: *anyopaque) i64 = null,
        /// Sets the pointer shape over the client area of a window. Null:
        /// the backend keeps its own shape.
        setCursor: ?*const fn (ptr: *anyopaque, w: *Window, shape: Cursor) void = null,
        /// Puts data of a type on the clipboard of the system. The core
        /// calls it with the type `STRING` and UTF-8 text.
        clipboardSet: ?*const fn (ptr: *anyopaque, typ: []const u8, data: []const u8) void = null,
        /// The data of a type on the clipboard of the system, in memory of
        /// `gpa`. Null: the system has no data of the type, or the data of
        /// the last `clipboardSet` is still the latest.
        clipboardGet: ?*const fn (ptr: *anyopaque, gpa: std.mem.Allocator, typ: []const u8) ?[]u8 = null,
        /// Turns the input method of a window on for a text widget with the
        /// focus, or off. `rect` is the place of the text in logical pixels
        /// of the window, for the candidate window of the input method.
        textInput: ?*const fn (ptr: *anyopaque, w: *Window, on: bool, rect: geom.Rect) void = null,
        /// The keyboard of ztk (`ztk::keyboard`) is on for the text input
        /// of the window: a backend with a keyboard of the system on the
        /// screen keeps it hidden, and still takes the keys of a hardware
        /// keyboard (ztk#2428).
        ownKeyboard: ?*const fn (ptr: *anyopaque, w: *Window, on: bool) void = null,
        /// The orientation of the screen that a phone keeps for the window
        /// (`wm attributes -orientation`).
        setOrientation: ?*const fn (ptr: *anyopaque, w: *Window, o: Orientation) void = null,
        /// Multiplies the density of the window by `factor` (`wm attributes
        /// -zoom`): the backend gives the new scale and the new logical size.
        setZoom: ?*const fn (ptr: *anyopaque, w: *Window, factor: f32) void = null,
        /// The text of the focused text widget around the insert cursor,
        /// up to 256 characters on each side, in UTF-8, after each change of the
        /// focus, the text, or the cursor. A soft keyboard reads it for its
        /// corrections and for `delete_surrounding` and `cursor_move`. The
        /// strings live until the call returns.
        textContext: ?*const fn (ptr: *anyopaque, w: *Window, before: []const u8, after: []const u8) void = null,
        /// The insert cursor of the focused text widget in logical pixels
        /// of its window, after each change: x and y of its top, w 0, and
        /// the height of its line. All 0 when the cursor is out of view.
        /// An input method shows its candidates beside it.
        textCaret: ?*const fn (ptr: *anyopaque, w: *Window, rect: geom.Rect) void = null,
        /// The selected text of the text widget with the focus, and true
        /// when the widget accepts typed text, for the Services of macOS
        /// (ztk#1075). An empty text: no selection, or no text widget.
        textSelection: ?*const fn (ptr: *anyopaque, w: *Window, text: []const u8, editable: bool) void = null,
        /// The dark mode and the accent color of the system. A backend
        /// gives an `appearance` event when they change.
        appearance: ?*const fn (ptr: *anyopaque) Appearance = null,
        /// The color of the system now for an index of GetSysColor of
        /// Windows, for the names of Tk such as SystemButtonFace
        /// (ztk#2521). A backend gives an `appearance` event when the
        /// colors change.
        systemColor: ?*const fn (ptr: *anyopaque, index: u8) ?geom.Color = null,
        /// The font render settings of the desktop (ztk#2170): the dpi, the
        /// anti-aliasing, and the hinting. A backend gives an `appearance`
        /// event when they change.
        fontRender: ?*const fn (ptr: *anyopaque) @import("../text/fontrender.zig").Settings = null,
        /// Runs a native file dialog to its end, as `tk_getOpenFile`,
        /// `tk_getSaveFile`, and `tk_chooseDirectory` need. Null: the dialog
        /// was canceled, or it could not show.
        fileDialog: ?*const fn (ptr: *anyopaque, gpa: std.mem.Allocator, opts: *const FileDialog) ?FileDialogResult = null,
        /// Runs a native message box to its end, as `tk_messageBox` needs,
        /// and gives the name of the button that closed it, or null when it
        /// could not show.
        messageBox: ?*const fn (ptr: *anyopaque, opts: *const MessageBox) ?MessageBox.Button = null,
        /// Runs a native color dialog to its end, as `tk_chooseColor`
        /// needs. Null: the dialog was canceled, or it could not show.
        colorDialog: ?*const fn (ptr: *anyopaque, gpa: std.mem.Allocator, opts: *const ColorDialog) ?geom.Color = null,
        /// Runs a native font dialog to its end, as `tk fontchooser show`
        /// needs. Null: the dialog was canceled, or it could not show.
        fontDialog: ?*const fn (ptr: *anyopaque, gpa: std.mem.Allocator, opts: *const FontDialog) ?FontChoice = null,
        /// Shows a native font panel that stays open, as the one of Tk on
        /// macOS, with `opts.initial` as its font, or makes the font and
        /// the title of the open panel new. Null hides the panel. Each
        /// choice of the user, and a close by the user, come as a
        /// `font_panel` event.
        fontPanel: ?*const fn (ptr: *anyopaque, opts: ?*const FontDialog) void = null,
        /// Runs a drag of files or text out of a window to its end, in the
        /// modal loop of the system, and gives the action of the target.
        dragStart: ?*const fn (ptr: *anyopaque, w: *Window, d: DragData) DragAction = null,
        /// The scheme of the title bar and the frame of the system for a
        /// window: dark or light, as the scheme of the app.
        setWindowDark: ?*const fn (ptr: *anyopaque, w: *Window, dark: bool) void = null,
        /// Sets the full screen and the topmost state of a window, from
        /// `wm attributes`.
        setWindowState: ?*const fn (ptr: *anyopaque, w: *Window, s: WindowState) void = null,
        /// The setting of the system to show less motion, which
        /// `ztk::animate` follows unless a script sets `reduce`. The core
        /// reads it at the start and on each `appearance` event.
        /// True when a window is maximized now, for `wm state` and
        /// `wm attributes -zoomed`.
        windowZoomed: ?*const fn (ptr: *anyopaque, w: *Window) bool = null,
        /// Minimizes a window, or puts it back, for `wm iconify`,
        /// `wm deiconify`, and `wm state`. Null: `wm iconify` asks for
        /// `windowAction(.minimize)`, and `wm deiconify` keeps the window
        /// where it is.
        setIconic: ?*const fn (ptr: *anyopaque, w: *Window, on: bool) void = null,
        /// Hides a window, or shows it again, for `wm withdraw`, `wm
        /// deiconify`, and `wm state`. Null: a withdrawn window stays on
        /// the screen with its last frame.
        setVisible: ?*const fn (ptr: *anyopaque, w: *Window, on: bool) void = null,
        /// True when a window is minimized now, for `wm state` and
        /// `winfo ismapped`.
        windowIconic: ?*const fn (ptr: *anyopaque, w: *Window) bool = null,
        /// The size of the screen in logical pixels, or null when the
        /// backend does not know it: `winfo screenwidth`.
        screenSize: ?*const fn (ptr: *anyopaque) ?geom.Size = null,
        /// The area that a popup at the point `at` of `w` can use, in the
        /// logical pixels of `w`: the work area of the monitor, or the
        /// viewport of the page. Null: the backend does not know it.
        popupArea: ?*const fn (ptr: *anyopaque, w: *Window, at: geom.Point) ?geom.Rect = null,
        /// The place of a window on the screen. Null: the backend does
        /// not know it, as on Wayland.
        windowOrigin: ?*const fn (ptr: *anyopaque, w: *Window) ?WindowPlace = null,
        /// Moves the frame of a window to a place on the screen, in
        /// logical pixels from the top left of the main screen, for
        /// `wm geometry +X+Y`. Null: the system places each window.
        moveWindow: ?*const fn (ptr: *anyopaque, w: *Window, frame: geom.Point) void = null,
        /// Puts the frame of a window `off` from the right edge of the
        /// screen for `corner[0]`, and from the bottom edge for
        /// `corner[1]` (from the left or the top edge for false), in
        /// logical pixels, for `wm geometry -X-Y`. Null: the core places
        /// the frame with `windowOrigin` and `moveWindow`.
        placeCorner: ?*const fn (ptr: *anyopaque, w: *Window, off: geom.Point, corner: [2]bool) void = null,
        /// Adds the misspelled words of `text` to `out`, as UTF-8 byte
        /// ranges, for `-spellcheck` (ztk#1080). `lang` is a language
        /// tag such as `en-US`; empty is the language of the user. Null:
        /// the system has no spell check.
        spellCheck: ?*const fn (ptr: *anyopaque, lang: []const u8, text: []const u8, out: *std.ArrayListUnmanaged(SpellRange)) void = null,
        /// The suggestions of the system for a misspelled word, at most
        /// 5, each allocated with `gpa`, as the list.
        spellSuggest: ?*const fn (ptr: *anyopaque, lang: []const u8, word: []const u8, gpa: std.mem.Allocator) [][]u8 = null,
        /// The automatic correction of the system for a word, allocated
        /// with `gpa`, or null when it has none, for `-autocorrect`.
        spellCorrect: ?*const fn (ptr: *anyopaque, lang: []const u8, word: []const u8, gpa: std.mem.Allocator) ?[]u8 = null,
        /// Adds a word to the dictionary of the user (`add`), or ignores
        /// it for the session.
        spellLearn: ?*const fn (ptr: *anyopaque, lang: []const u8, word: []const u8, add: bool) void = null,
        /// The frame that the core draws for a window. Null: the system
        /// draws the frame of each window.
        decorations: ?*const fn (ptr: *anyopaque, w: *Window) Decorations = null,
        /// The title bar settings of the desktop. Null: the defaults.
        titlebarPrefs: ?*const fn (ptr: *anyopaque) ?*const TitlebarPrefs = null,
        /// Sends a request of the drawn title bar to the compositor.
        windowAction: ?*const fn (ptr: *anyopaque, w: *Window, a: WindowAction) void = null,
        reducedMotion: ?*const fn (ptr: *anyopaque) bool = null,
        /// The lines of one step of a wheel in the settings of the system
        /// (3 on Windows by default), or null for no setting. A container
        /// that scrolls moves this many lines for each step (ztk#1079).
        wheelLines: ?*const fn (ptr: *anyopaque) ?f32 = null,

        // The native menus. A backend with `native_menus` has each of these
        // functions. The core calls them on the UI thread. The backend
        // answers with `menu` events. `docs/dev/menus.md` has the design.

        /// Defines a menu or replaces each of its entries. The core calls it
        /// for each menu before the menu is in a menu bar, in a cascade, or
        /// posted, and again after each change of the menu.
        menuSet: ?*const fn (ptr: *anyopaque, menu: *const Menu) void = null,
        /// Changes one entry of a menu and keeps the count of entries, for
        /// example the indicator of a check entry.
        menuEntrySet: ?*const fn (ptr: *anyopaque, id: MenuId, index: u32, entry: *const MenuEntry) void = null,
        /// Removes a menu. The core removes it from each bar and each cascade first.
        menuDrop: ?*const fn (ptr: *anyopaque, id: MenuId) void = null,
        /// Sets the menu bar of a window (`toplevel -menu`). The cascades of
        /// the menu are the menus of the bar. 0 removes the bar. On macOS
        /// the system menu bar shows the bar of the key window. With no
        /// `setMenuBar`, the core draws the bar.
        setMenuBar: ?*const fn (ptr: *anyopaque, w: *Window, id: MenuId) void = null,
        /// Shows a menu as a popup at a point of a window, in logical pixels
        /// (`post` and `tk_popup`). When `entry` is 0 or more, that entry
        /// goes at the point. A backend with a modal menu loop returns after
        /// the menu closes and queues the events of the menu.
        postMenu: ?*const fn (ptr: *anyopaque, w: *Window, id: MenuId, at: geom.Point, entry: i32) void = null,
        /// Closes a posted menu and its open cascades (`unpost`).
        unpostMenu: ?*const fn (ptr: *anyopaque, id: MenuId) void = null,
        /// Gives the backend the handler for `opening` and `select`. The
        /// core calls it one time, before the first menu call. A backend
        /// without it queues `opening` and `select` as `menu` events.
        setMenuHandler: ?*const fn (ptr: *anyopaque, h: MenuHandler) void = null,

        // The tray or status icons. `docs/dev/platform-features.md` has the design.

        /// Shows an icon in the tray (the notification area of Windows, the
        /// menu bar of macOS). `w` is the window that gets its events.
        /// `template` is for macOS, which draws a template icon in the colors
        /// of the menu bar. Gives 0 when the system has no tray.
        trayCreate: ?*const fn (ptr: *anyopaque, w: *Window, icon: TrayIcon, template: bool, tooltip: []const u8) TrayId = null,
        /// Changes the icon, the tooltip, and the menu of a tray. A menu of 0
        /// is no menu. A tray with a menu shows it in the backend.
        traySet: ?*const fn (ptr: *anyopaque, id: TrayId, icon: TrayIcon, template: bool, tooltip: []const u8, menu: MenuId) void = null,
        /// Removes a tray icon.
        trayDrop: ?*const fn (ptr: *anyopaque, id: TrayId) void = null,

        /// The icon of a window from `wm iconphoto`: one image for each
        /// size that the script gives, in its order. `default` is true for
        /// `-default`, the icon of the app and of its later windows.
        setIcon: ?*const fn (ptr: *anyopaque, w: *Window, icons: []const TrayIcon, default: bool) void = null,

        /// The name of the native look of the platform for the platform
        /// sheet of the modern theme (`windows`), or null for the default.
        nativeLook: ?*const fn (ptr: *anyopaque) ?[]const u8 = null,

        /// True when the fine scroll steps of a touchpad already carry
        /// the momentum of the system after the fingers lift: the momentum
        /// events of AppKit, and the wheel events of a browser. A view then
        /// follows each step and adds no glide of its own (ztk#824).
        systemMomentum: ?*const fn (ptr: *anyopaque) bool = null,
        /// False: the platform has `taskbarSet` and `attention`, but no
        /// button to show them now (a browser with no app badge).
        taskbarReady: ?*const fn (ptr: *anyopaque) bool = null,

        /// Gives the backend the function that lays out and draws one
        /// window at a new size at once. A system that runs a loop of its
        /// own while the user drags the edge of a window (the live resize of
        /// AppKit) calls it for each new size, so the content follows the
        /// edge. The backend queues no resize event for a size that the
        /// hook handled.
        setLiveResize: ?*const fn (ptr: *anyopaque, hook: LiveResize) void = null,
        /// Gives the backend the function that lists the accessible nodes
        /// of a window. A backend with the entry gives the nodes to the
        /// screen readers of the system.
        setAccessTree: ?*const fn (ptr: *anyopaque, hook: AccessTree) void = null,
        /// The keyboard focus moved to the node `id` of a window. A backend
        /// tells the screen readers, which follow the focus.
        accessFocus: ?*const fn (ptr: *anyopaque, w: *Window, id: u64) void = null,
        /// The nodes of a window can have changed: a frame laid out or
        /// painted something, or a script set a text of a node. It comes
        /// often, so a backend only takes a note of it.
        accessChanged: ?*const fn (ptr: *anyopaque, w: *Window) void = null,
        /// Gives the screen readers a text to speak, from a live region
        /// of `w` or from `ztk::announce`, with the focus where it is.
        /// Polite waits for what the reader says now; assertive speaks
        /// at once.
        announce: ?*const fn (ptr: *anyopaque, w: *Window, text: []const u8, politeness: Politeness) void = null,

        /// The text engine of the system for the fonts of the app
        /// (`text/system.zig`), or null for the TrueType faces of ztk.
        textSystem: ?*const fn (ptr: *anyopaque) ?@import("../text/system.zig").System = null,

        // The direct APIs of macOS (`ztk::mac::*`, ztk#65). Only the AppKit
        // backend has them, and the commands give an error elsewhere.

        /// The menu of the Dock icon, or 0 for no menu of the app.
        macDockMenu: ?*const fn (ptr: *anyopaque, id: MenuId) void = null,
        /// The tabs of a window: the tabbing mode, and the group of the
        /// windows that join one tab bar. An empty group is the default.
        macTabbing: ?*const fn (ptr: *anyopaque, w: *Window, mode: Tabbing, group: []const u8) void = null,
        /// Sets the title bar of a window, and gives the height in points of
        /// the title bar over the content: 0 unless the content is full size.
        macTitlebar: ?*const fn (ptr: *anyopaque, w: *Window, tb: Titlebar) f32 = null,
        /// Puts the content of a window in its title bar, with the widgets
        /// of `area` in it (`ztk::titlebar`), and gives their room.
        titlebarArea: ?*const fn (ptr: *anyopaque, w: *Window, area: TitlebarArea) TitlebarSlots = null,
        /// Shows the definition of a word in the popover of Look Up, with
        /// the start of its baseline at x, y of the window, in points.
        macLookUp: ?*const fn (ptr: *anyopaque, w: *Window, text: []const u8, x: f32, y: f32) void = null,
        /// The materials of the system under the holes of the last frame
        /// of a window (the CSS property `backdrop`, ztk#1073), in device
        /// pixels. The app calls it on the main thread after each paint;
        /// the backend changes its views only when the list changes. With
        /// this entry, the app paints a hole in place of the background.
        setMaterials: ?*const fn (ptr: *anyopaque, w: *Window, list: []const @import("../scene.zig").Backdrop) void = null,
        /// True when the renderer of each window draws the quads of
        /// external images (`text/external.zig`): a texture of its own for
        /// each image, such as the frame of a web view. With false, a web
        /// view draws its frame from the image page of the atlas, at a
        /// smaller scale when the frame is larger than the page.
        external_images: bool = false,
        /// The target of each window draws subpixel glyphs: the CPU
        /// renderer on an opaque window (ztk#2170). The core asks for
        /// them only then, and gray glyphs on the other targets.
        lcd_text: bool = false,
        /// With `setMaterials`: false for a window that shows no material,
        /// such as a window of the CPU renderer of Windows, with no alpha.
        /// The app then paints the background in place of a hole. With no
        /// entry, each window shows the materials.
        hasMaterials: ?*const fn (ptr: *anyopaque, w: *Window) bool = null,
        /// The native views of a phone (`ztk::ios`, docs/dev/native-mobile-ui.md).
        /// `args` is one request of the low-level command, such as
        /// `{new Label}` or `{set 3 text Hello}`. The backend writes the
        /// result or the error message to `out` with `gpa`, and gives
        /// false for an error. Only a backend with native views has it.
        native: ?*const fn (ptr: *anyopaque, gpa: std.mem.Allocator, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool = null,
        /// Gives the backend the function that answers the questions of
        /// its native views at once, such as the number of rows of a list.
        nativeQuery: ?*const fn (ptr: *anyopaque, q: NativeQuery) void = null,
        /// The direct API of Windows (ztk#66): the system backdrop of a
        /// window. False when the system has none (before Windows 11 22H2).
        winBackdrop: ?*const fn (ptr: *anyopaque, w: *Window, kind: Backdrop) bool = null,
        /// The tasks of the jump list of the app; an empty list removes
        /// it. False when the shell refused the list.
        winJumpTasks: ?*const fn (ptr: *anyopaque, tasks: []const JumpTask) bool = null,
        /// Makes this program a handler of a file extension for the user,
        /// or with `remove` takes it back. False when the system refused.
        winFileAssoc: ?*const fn (ptr: *anyopaque, assoc: FileAssoc, remove: bool) bool = null,
        /// The buttons of the thumbnail of the taskbar button of a window,
        /// at most `max_thumb_buttons`. A click gives a `thumb` event with
        /// the index of the button.
        winThumbBar: ?*const fn (ptr: *anyopaque, w: *Window, buttons: []const ThumbButton) void = null,

        // The taskbar or dock button (ztk#61).

        /// Shows the progress and the badge of `state` on the button of `w`.
        taskbarSet: ?*const fn (ptr: *anyopaque, w: *Window, state: Taskbar) void = null,
        /// Asks for the attention of the user with the button of `w`.
        /// `critical` keeps the request until the window has the focus.
        attention: ?*const fn (ptr: *anyopaque, w: *Window, critical: bool) void = null,
        // The recent documents of the app (ztk#64).

        /// Adds a file to the recent documents of the app. `path` is a
        /// full host path in UTF-8 with `/` between the parts. Gives false
        /// when the system refuses it.
        recentAdd: ?*const fn (ptr: *anyopaque, path: []const u8) bool = null,
        /// Empties the recent documents of the app, and only of the app.
        recentClear: ?*const fn (ptr: *anyopaque) void = null,
        // The global shortcuts (ztk#63).

        /// Registers a shortcut that works when the app has no focus: the
        /// key `keysym` with the modifiers `shift`, `control`, `mod1` (Alt),
        /// and `mod4` (the logo key) of `mods`. Its presses come as `hotkey`
        /// events for `w`. Gives 0 when the system refuses it, for example
        /// when another app has the shortcut.
        hotkeyAdd: ?*const fn (ptr: *anyopaque, w: *Window, mods: event.Mods, keysym: u32) HotkeyId = null,
        hotkeyRemove: ?*const fn (ptr: *anyopaque, id: HotkeyId) void = null,
        /// Sets the kinds of data that `w` accepts from the drops of other
        /// apps (ztk#62). No kind stops the drops. The drags come as `drop`
        /// events.
        dropTypes: ?*const fn (ptr: *anyopaque, w: *Window, types: DropTypes) void = null,
        /// Gives the backend the function that finds the drop target at a
        /// point of a window, for a system whose source gets an answer
        /// for each point of the drag (X11, Wayland).
        setDropTest: ?*const fn (ptr: *anyopaque, hook: DropTest) void = null,
        /// Shows the share sheet of the system with `items` (ztk#903),
        /// next to `anchor`, a box of `w` in logical pixels, or in the
        /// middle of the screen with no window. The end comes as one
        /// `shared` event, unless the result is not `ok`.
        shareShow: ?*const fn (ptr: *anyopaque, w: ?*Window, anchor: geom.Rect, items: ShareItems) ShareResult = null,
    };

    pub fn hasShare(p: Platform) bool {
        return p.vtable.shareShow != null;
    }
    pub fn shareShow(p: Platform, w: ?*Window, anchor: geom.Rect, items: ShareItems) ShareResult {
        const f = p.vtable.shareShow orelse return .failed;
        return f(p.ptr, w, anchor, items);
    }

    pub fn hasRecent(p: Platform) bool {
        return p.vtable.recentAdd != null and p.vtable.recentClear != null;
    }
    pub fn recentAdd(p: Platform, path: []const u8) bool {
        const f = p.vtable.recentAdd orelse return false;
        return f(p.ptr, path);
    }
    pub fn recentClear(p: Platform) void {
        if (p.vtable.recentClear) |f| f(p.ptr);
    }

    pub fn hasNativeMenus(p: Platform) bool {
        return p.native_menus and p.vtable.menuSet != null and p.vtable.postMenu != null;
    }
    /// True when a ttk::combobox shows its list as a native menu.
    pub fn hasNativeLists(p: Platform) bool {
        return p.native_lists and p.hasNativeMenus();
    }
    /// True when the backend shows the menu bar of a window (`setMenuBar`).
    /// A backend with native menus and no `setMenuBar` (Android) gets the
    /// bar drawn by the core, and each cascade of the bar opens as a native menu.
    pub fn hasNativeMenuBar(p: Platform) bool {
        return p.hasNativeMenus() and p.vtable.setMenuBar != null;
    }
    /// True when the core sends the entries of a menu to the backend: a
    /// backend with native menus, or with native menus for trays only.
    pub fn sendsMenus(p: Platform) bool {
        return p.hasNativeMenus() or (p.tray_menus and p.vtable.menuSet != null);
    }
    pub fn menuSet(p: Platform, menu: *const Menu) void {
        if (p.vtable.menuSet) |f| f(p.ptr, menu);
    }
    pub fn menuEntrySet(p: Platform, id: MenuId, index: u32, entry: *const MenuEntry) void {
        if (p.vtable.menuEntrySet) |f| f(p.ptr, id, index, entry);
    }
    pub fn menuDrop(p: Platform, id: MenuId) void {
        if (p.vtable.menuDrop) |f| f(p.ptr, id);
    }
    pub fn setMenuBar(p: Platform, w: *Window, id: MenuId) void {
        if (w.guest != null) return;
        if (p.vtable.setMenuBar) |f| f(p.ptr, w, id);
    }
    pub fn postMenu(p: Platform, w: *Window, id: MenuId, at: geom.Point, entry: i32) void {
        if (w.guest != null) return;
        if (p.vtable.postMenu) |f| f(p.ptr, w, id, at, entry);
    }
    pub fn unpostMenu(p: Platform, id: MenuId) void {
        if (p.vtable.unpostMenu) |f| f(p.ptr, id);
    }
    pub fn hasTray(p: Platform) bool {
        // A browser has no tray, and the web build has no tray code (ztk#845).
        if (comptime web) return false;
        return p.vtable.trayCreate != null and p.vtable.traySet != null and p.vtable.trayDrop != null;
    }
    pub fn trayCreate(p: Platform, w: *Window, icon: TrayIcon, template: bool, tooltip: []const u8) TrayId {
        if (w.guest != null) return 0;
        const f = p.vtable.trayCreate orelse return 0;
        return f(p.ptr, w, icon, template, tooltip);
    }
    pub fn traySet(p: Platform, id: TrayId, icon: TrayIcon, template: bool, tooltip: []const u8, menu: MenuId) void {
        if (p.vtable.traySet) |f| f(p.ptr, id, icon, template, tooltip, menu);
    }
    pub fn setIcon(p: Platform, w: *Window, icons: []const TrayIcon, default: bool) void {
        if (w.guest != null) return;
        if (p.vtable.setIcon) |f| f(p.ptr, w, icons, default);
    }
    pub fn trayDrop(p: Platform, id: TrayId) void {
        if (p.vtable.trayDrop) |f| f(p.ptr, id);
    }
    pub fn hasTaskbar(p: Platform) bool {
        if (p.vtable.taskbarReady) |f| if (!f(p.ptr)) return false;
        return p.vtable.taskbarSet != null and p.vtable.attention != null;
    }
    pub fn taskbarSet(p: Platform, w: *Window, state: Taskbar) void {
        if (w.guest != null) return;
        if (p.vtable.taskbarSet) |f| f(p.ptr, w, state);
    }
    pub fn attention(p: Platform, w: *Window, critical: bool) void {
        const h = w.onHost() orelse return;
        if (p.vtable.attention) |f| f(p.ptr, h.win, critical);
    }
    pub fn hasHotkeys(p: Platform) bool {
        // A page gets no key of another app: no global shortcut in a browser.
        if (comptime web) return false;
        return p.vtable.hotkeyAdd != null and p.vtable.hotkeyRemove != null;
    }
    pub fn hotkeyAdd(p: Platform, w: *Window, mods: event.Mods, keysym: u32) HotkeyId {
        if (w.guest != null) return 0;
        const f = p.vtable.hotkeyAdd orelse return 0;
        return f(p.ptr, w, mods, keysym);
    }
    pub fn hotkeyRemove(p: Platform, id: HotkeyId) void {
        if (p.vtable.hotkeyRemove) |f| f(p.ptr, id);
    }
    pub fn textSystem(p: Platform) ?@import("../text/system.zig").System {
        const f = p.vtable.textSystem orelse return null;
        return f(p.ptr);
    }
    pub fn hasDrops(p: Platform) bool {
        return p.vtable.dropTypes != null;
    }
    pub fn dropTypes(p: Platform, w: *Window, types: DropTypes) void {
        if (w.guest != null) return;
        if (p.vtable.dropTypes) |f| f(p.ptr, w, types);
    }
    pub fn setDropTest(p: Platform, hook: DropTest) void {
        if (p.vtable.setDropTest) |f| f(p.ptr, hook);
    }
    pub fn setAccessTree(p: Platform, hook: AccessTree) void {
        if (p.vtable.setAccessTree) |f| f(p.ptr, hook);
    }
    pub fn announce(p: Platform, w: *Window, text: []const u8, politeness: Politeness) void {
        const h = w.onHost() orelse return;
        if (p.vtable.announce) |f| f(p.ptr, h.win, text, politeness);
    }
    pub fn accessChanged(p: Platform, w: *Window) void {
        const h = w.onHost() orelse return;
        if (p.vtable.accessChanged) |f| f(p.ptr, h.win);
    }
    pub fn accessFocus(p: Platform, w: *Window, id: u64) void {
        const h = w.onHost() orelse return;
        if (p.vtable.accessFocus) |f| f(p.ptr, h.win, id);
    }
    pub fn setLiveResize(p: Platform, hook: LiveResize) void {
        if (p.vtable.setLiveResize) |f| f(p.ptr, hook);
    }

    pub fn systemMomentum(p: Platform) bool {
        const f = p.vtable.systemMomentum orelse return false;
        return f(p.ptr);
    }

    pub fn nativeLook(p: Platform) ?[]const u8 {
        const f = p.vtable.nativeLook orelse return null;
        return f(p.ptr);
    }
    pub fn setMenuHandler(p: Platform, h: MenuHandler) void {
        if (p.vtable.setMenuHandler) |f| f(p.ptr, h);
    }

    /// Null: the backend has no appearance of the system.
    pub fn hasMessageBox(p: Platform) bool {
        return p.vtable.messageBox != null;
    }
    pub fn messageBox(p: Platform, opts: *const MessageBox) ?MessageBox.Button {
        const f = p.vtable.messageBox orelse return null;
        return f(p.ptr, opts);
    }
    pub fn setWindowDark(p: Platform, w: *Window, dark: bool) void {
        if (w.guest != null) return;
        if (p.vtable.setWindowDark) |f| f(p.ptr, w, dark);
    }
    pub fn hasWindowState(p: Platform) bool {
        return p.vtable.setWindowState != null;
    }
    pub fn setWindowState(p: Platform, w: *Window, s: WindowState) void {
        if (w.guest != null) return;
        if (p.vtable.setWindowState) |f| f(p.ptr, w, s);
    }
    /// True when the window is maximized now, or null on a backend that
    /// does not know. The user can change the state with the title bar.
    pub fn windowZoomed(p: Platform, w: *Window) ?bool {
        if (w.guest != null) return null;
        const f = p.vtable.windowZoomed orelse return null;
        return f(p.ptr, w);
    }
    /// Minimizes a window, or puts it back. A backend with no
    /// `setIconic` gets `windowAction(.minimize)` to minimize.
    pub fn setVisible(p: Platform, w: *Window, on: bool) void {
        if (w.guest != null) return;
        if (p.vtable.setVisible) |f| f(p.ptr, w, on);
    }
    pub fn setIconic(p: Platform, w: *Window, on: bool) void {
        if (w.guest != null) return;
        if (p.vtable.setIconic) |f| return f(p.ptr, w, on);
        if (on) p.windowAction(w, .minimize);
    }
    /// True when the window is minimized now, or null on a backend that
    /// does not know. The user can put the window back with the taskbar.
    pub fn windowIconic(p: Platform, w: *Window) ?bool {
        if (w.guest != null) return null;
        const f = p.vtable.windowIconic orelse return null;
        return f(p.ptr, w);
    }
    /// The size of the screen in logical pixels, or null on a backend
    /// that does not know it.
    pub fn screenSize(p: Platform) ?geom.Size {
        const f = p.vtable.screenSize orelse return null;
        return f(p.ptr);
    }
    /// The area that a popup at the point `at` of `w` can use, or null
    /// when the backend does not know it (`VTable.popupArea`).
    pub fn popupArea(p: Platform, w: *Window, at: geom.Point) ?geom.Rect {
        if (w.guest != null) return null;
        const f = p.vtable.popupArea orelse return null;
        return f(p.ptr, w, at);
    }
    /// The place of the client area of a window on the screen, or null on
    /// a backend that does not know it.
    pub fn windowOrigin(p: Platform, w: *Window) ?WindowPlace {
        const h = w.onHost() orelse return null;
        const f = p.vtable.windowOrigin orelse return null;
        const o = f(p.ptr, h.win) orelse return null;
        return .{ .frame = o.frame.offset(h.at.x, h.at.y), .client = o.client.offset(h.at.x, h.at.y) };
    }
    /// Moves the frame of a window to a place on the screen, on a backend
    /// that can.
    pub fn moveWindow(p: Platform, w: *Window, frame: geom.Point) void {
        if (w.guest != null) return;
        if (p.vtable.moveWindow) |f| f(p.ptr, w, frame);
    }
    /// True when the backend has spell check.
    pub fn hasSpellCheck(p: Platform) bool {
        return p.vtable.spellCheck != null;
    }
    /// Adds the misspelled words of `text` to `out`, on a backend with
    /// spell check.
    pub fn spellCheck(p: Platform, lang: []const u8, text: []const u8, out: *std.ArrayListUnmanaged(SpellRange)) void {
        if (p.vtable.spellCheck) |f| f(p.ptr, lang, text, out);
    }
    /// The suggestions for a misspelled word, each allocated with `gpa`.
    pub fn spellSuggest(p: Platform, lang: []const u8, word: []const u8, gpa: std.mem.Allocator) [][]u8 {
        const f = p.vtable.spellSuggest orelse return &.{};
        return f(p.ptr, lang, word, gpa);
    }
    /// The automatic correction of the system for a word, allocated with
    /// `gpa`, or null.
    pub fn spellCorrect(p: Platform, lang: []const u8, word: []const u8, gpa: std.mem.Allocator) ?[]u8 {
        const f = p.vtable.spellCorrect orelse return null;
        return f(p.ptr, lang, word, gpa);
    }
    /// Adds a word to the dictionary of the user, or ignores it for the
    /// session.
    pub fn spellLearn(p: Platform, lang: []const u8, word: []const u8, add: bool) void {
        if (p.vtable.spellLearn) |f| f(p.ptr, lang, word, add);
    }
    /// The frame that the core draws for a window. The default has no frame.
    pub fn hasTitlebarArea(p: Platform) bool {
        return p.vtable.titlebarArea != null;
    }
    pub fn titlebarArea(p: Platform, w: *Window, area: TitlebarArea) TitlebarSlots {
        if (w.guest != null) return .{};
        const f = p.vtable.titlebarArea orelse return .{};
        return f(p.ptr, w, area);
    }
    pub fn titlebarPrefs(p: Platform) TitlebarPrefs {
        const f = p.vtable.titlebarPrefs orelse return .{};
        return if (f(p.ptr)) |x| x.* else .{};
    }
    pub fn decorations(p: Platform, w: *Window) Decorations {
        if (w.guest != null) return .{};
        const f = p.vtable.decorations orelse return .{};
        return f(p.ptr, w);
    }
    pub fn windowAction(p: Platform, w: *Window, a: WindowAction) void {
        if (w.guest != null) return;
        if (p.vtable.windowAction) |f| f(p.ptr, w, a);
    }
    /// Null: the backend does not know the setting.
    pub fn reducedMotion(p: Platform) ?bool {
        const f = p.vtable.reducedMotion orelse return null;
        return f(p.ptr);
    }
    pub fn wheelLines(p: Platform) ?f32 {
        const f = p.vtable.wheelLines orelse return null;
        return f(p.ptr);
    }
    pub fn hasColorDialog(p: Platform) bool {
        return p.vtable.colorDialog != null;
    }
    pub fn colorDialog(p: Platform, gpa: std.mem.Allocator, opts: *const ColorDialog) ?geom.Color {
        const f = p.vtable.colorDialog orelse return null;
        return f(p.ptr, gpa, opts);
    }
    pub fn hasFontDialog(p: Platform) bool {
        return p.vtable.fontDialog != null;
    }
    pub fn fontDialog(p: Platform, gpa: std.mem.Allocator, opts: *const FontDialog) ?FontChoice {
        const f = p.vtable.fontDialog orelse return null;
        return f(p.ptr, gpa, opts);
    }
    pub fn hasFontPanel(p: Platform) bool {
        return p.vtable.fontPanel != null;
    }
    pub fn fontPanel(p: Platform, opts: ?*const FontDialog) void {
        const f = p.vtable.fontPanel orelse return;
        f(p.ptr, opts);
    }
    pub fn hasFileDialog(p: Platform) bool {
        return p.vtable.fileDialog != null;
    }
    pub fn fileDialog(p: Platform, gpa: std.mem.Allocator, opts: *const FileDialog) ?FileDialogResult {
        const f = p.vtable.fileDialog orelse return null;
        return f(p.ptr, gpa, opts);
    }
    pub fn appearance(p: Platform) ?Appearance {
        const f = p.vtable.appearance orelse return null;
        return f(p.ptr);
    }

    /// The color of the system for an index of GetSysColor, or null when
    /// the backend reads none.
    pub fn systemColor(p: Platform, index: u8) ?geom.Color {
        const f = p.vtable.systemColor orelse return null;
        return f(p.ptr, index);
    }

    /// The font render settings of the desktop, or null when the backend
    /// reads none.
    pub fn fontRender(p: Platform) ?@import("../text/fontrender.zig").Settings {
        const f = p.vtable.fontRender orelse return null;
        return f(p.ptr);
    }

    pub fn setOrientation(p: Platform, w: *Window, o: Orientation) void {
        if (w.guest != null) return;
        if (p.vtable.setOrientation) |f| f(p.ptr, w, o);
    }
    pub fn setZoom(p: Platform, w: *Window, factor: f32) void {
        if (w.guest != null) return;
        if (p.vtable.setZoom) |f| f(p.ptr, w, factor);
    }

    pub fn ownKeyboard(p: Platform, w: *Window, on: bool) void {
        const h = w.onHost() orelse return;
        if (p.vtable.ownKeyboard) |f| f(p.ptr, h.win, on);
    }

    pub fn textInput(p: Platform, w: *Window, on: bool, rect: geom.Rect) void {
        const h = w.onHost() orelse return;
        if (p.vtable.textInput) |f| f(p.ptr, h.win, on, rect.translate(h.at.x, h.at.y));
    }

    pub fn hasTextContext(p: Platform) bool {
        return p.vtable.textContext != null;
    }
    pub fn textContext(p: Platform, w: *Window, before: []const u8, after: []const u8) void {
        const h = w.onHost() orelse return;
        if (p.vtable.textContext) |f| f(p.ptr, h.win, before, after);
    }

    pub fn hasTextCaret(p: Platform) bool {
        return p.vtable.textCaret != null;
    }
    pub fn textCaret(p: Platform, w: *Window, rect: geom.Rect) void {
        const h = w.onHost() orelse return;
        if (p.vtable.textCaret) |f| f(p.ptr, h.win, rect.translate(h.at.x, h.at.y));
    }

    pub fn hasTextSelection(p: Platform) bool {
        return p.vtable.textSelection != null;
    }
    pub fn textSelection(p: Platform, w: *Window, text: []const u8, editable: bool) void {
        const h = w.onHost() orelse return;
        if (p.vtable.textSelection) |f| f(p.ptr, h.win, text, editable);
    }

    pub fn clipboardSet(p: Platform, typ: []const u8, data: []const u8) void {
        if (p.vtable.clipboardSet) |f| f(p.ptr, typ, data);
    }

    pub fn clipboardGet(p: Platform, gpa: std.mem.Allocator, typ: []const u8) ?[]u8 {
        const f = p.vtable.clipboardGet orelse return null;
        return f(p.ptr, gpa, typ);
    }

    pub fn setCursor(p: Platform, w: *Window, shape: Cursor) void {
        const h = w.onHost() orelse return;
        if (p.vtable.setCursor) |f| f(p.ptr, h.win, shape);
    }

    pub fn target(p: Platform, w: *Window) Target {
        if (w.guest != null) return @import("../app.zig").App.idle_target;
        return p.vtable.target(p.ptr, w);
    }
    /// The name of the backend (`VTable.name`).
    pub fn backendName(p: Platform) []const u8 {
        return p.vtable.name;
    }
    pub fn createWindow(p: Platform, opts: WindowOptions) !*Window {
        return p.vtable.createWindow(p.ptr, opts);
    }
    pub fn destroyWindow(p: Platform, w: *Window) void {
        if (w.guest != null) return;
        p.vtable.destroyWindow(p.ptr, w);
    }
    pub fn setTitle(p: Platform, w: *Window, title: []const u8) void {
        if (w.guest == null) p.vtable.setTitle(p.ptr, w, title);
    }
    /// The container of a guest decides its size.
    pub fn requestSize(p: Platform, w: *Window, size: geom.Size) void {
        if (w.guest != null) w.size = size else p.vtable.requestSize(p.ptr, w, size);
    }
    pub fn requestFrame(p: Platform, w: *Window) void {
        if (w.guest) |g| return g.frame(g.ctx);
        p.vtable.requestFrame(p.ptr, w);
    }
    pub fn nowUs(p: Platform) i64 {
        return p.vtable.nowUs(p.ptr);
    }
    /// True when the clock runs by itself. With such a clock two frames
    /// can still read the same microsecond.
    pub fn clockRuns(p: Platform) bool {
        const f = p.vtable.clockRuns orelse return true;
        return f(p.ptr);
    }
    pub fn wait(p: Platform, timeout_us: ?i64) void {
        p.vtable.wait(p.ptr, timeout_us);
    }
    /// True when another thread can end a `wait` with `wake`.
    pub fn canWake(p: Platform) bool {
        return p.vtable.wake != null;
    }
    /// Ends the current or the next `wait`. Safe from any thread.
    pub fn wake(p: Platform) void {
        if (p.vtable.wake) |f| f(p.ptr);
    }
    pub fn poll(p: Platform, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) !void {
        return p.vtable.poll(p.ptr, gpa, out);
    }

    fn clockNow(ctx: ?*anyopaque) i64 {
        const p: *const Platform = @ptrCast(@alignCast(ctx.?));
        if (p.vtable.timerUs) |f| return f(p.ptr);
        return p.nowUs();
    }

    fn clockWait(ctx: ?*anyopaque, micros: ?i64) void {
        const p: *const Platform = @ptrCast(@alignCast(ctx.?));
        p.wait(micros);
    }

    /// The clock of the loop. `p` must stay at the same address while
    /// the clock is in use, so the App keeps its Platform and gives the
    /// address. This differs from the plan, which passes the value.
    pub fn clock(p: *const Platform) loop.Clock {
        return .{ .ctx = @constCast(p), .now = clockNow, .wait = clockWait };
    }
};

/// The answer of a request to another app of a shared display, in memory
/// of the allocator that the caller gives: the value, or the message, the
/// error info, and the error code of an error.
pub const SharedResult = struct {
    ok: bool,
    data: []const u8,
    info: []const u8 = "",
    code: []const u8 = "",
};

/// The callbacks of the app on a shared display, for the requests of the
/// other apps.
pub const SharedHost = struct {
    ctx: *anyopaque,
    /// The value of the type TYPE of the selection SELECTION, which the
    /// app owns.
    get: *const fn (ctx: *anyopaque, a: std.mem.Allocator, sel: []const u8, typ: []const u8) SharedResult,
    /// Another app took the selection, or cleared it.
    lost: *const fn (ctx: *anyopaque, sel: []const u8) void,
    /// The result of a script that another app sends.
    send: *const fn (ctx: *anyopaque, a: std.mem.Allocator, script: []const u8) SharedResult,
    /// Another app took the keyboard focus of the display.
    unfocus: *const fn (ctx: *anyopaque) void,
    /// A message of `toplevel -use` between apps: the fields after the
    /// word `embed` (embed.zig).
    /// Gives the answer, in memory of `a`.
    embed: ?*const fn (ctx: *anyopaque, a: std.mem.Allocator, fields: []const []const u8) []const u8 = null,
};

/// A display that several apps share, as apps share an X server: the
/// names of the apps for `send` and `winfo interps`, and the owners of
/// the selections. The headless backend has one on Linux and macOS when
/// ZTK_HEADLESS_DISPLAY names a folder (platform/hdisplay.zig).
pub const Shared = struct {
    ctx: *anyopaque,
    vt: *const VTable,

    pub const VTable = struct {
        /// Answers the requests that wait.
        serve: *const fn (ctx: *anyopaque) void,
        /// Gives the app the name, or the name with ` #2`, ` #3`, and so on.
        register: *const fn (ctx: *anyopaque, want: []const u8) anyerror![]const u8,
        /// Removes the name of the app from the display.
        unregister: *const fn (ctx: *anyopaque) anyerror!void,
        names: *const fn (ctx: *anyopaque, a: std.mem.Allocator) anyerror![]const []const u8,
        /// Makes the app the owner of the selection.
        own: *const fn (ctx: *anyopaque, sel: []const u8) anyerror!void,
        /// The selection has no owner after it. Another app that owned it
        /// hears of it.
        clear: *const fn (ctx: *anyopaque, sel: []const u8) anyerror!void,
        /// Takes the keyboard focus of the display from the app that has it.
        focus: *const fn (ctx: *anyopaque) anyerror!void,
        /// The value of a selection that another app owns, or null.
        get: *const fn (ctx: *anyopaque, a: std.mem.Allocator, sel: []const u8, typ: []const u8) anyerror!?SharedResult,
        /// The result of a script in the app with the name, or null when
        /// no app has it. With `wait` false, an empty result at once.
        send: *const fn (ctx: *anyopaque, a: std.mem.Allocator, app: []const u8, script: []const u8, wait: bool) anyerror!?SharedResult,
        /// A new place on the same display for another app of the process,
        /// as the app of a child interpreter, or null when the display
        /// has none.
        peer: ?*const fn (ctx: *anyopaque, gpa: std.mem.Allocator, host: SharedHost) anyerror!Shared = null,
        /// Ends a place of `peer`.
        close: ?*const fn (ctx: *anyopaque) void = null,
        /// Names a window of the app on the display by its id, for
        /// `toplevel -use` in another app, or drops the name.
        window: ?*const fn (ctx: *anyopaque, id: []const u8, on: bool) anyerror!void = null,
        /// Sends a message of `toplevel -use` to the app of the window
        /// with the id. With `wait`, gives its answer in memory of `a`;
        /// without, gives "". Null when no app has the window.
        embed: ?*const fn (ctx: *anyopaque, a: std.mem.Allocator, id: []const u8, fields: []const []const u8, wait: bool) anyerror!?[]const u8 = null,
    };
};
