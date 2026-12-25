//! The X11 backend: a client of the X Window System protocol (version 11)
//! over the Unix socket of the server, with no C library, for a desktop
//! with no Wayland compositor. Each toplevel has its own X window
//! (`XWin`), with its own atlas and its own last frame. The CPU frame
//! (`render/cpuframe.zig`) draws only the damage of each frame, and
//! `PutImage` sends the rows of the damage to the window in parts that fit
//! the largest request of the server. An event goes to the
//! window of its window field. The server sends the keys to the window
//! with the input focus, and FocusIn and FocusOut tell the core which
//! toplevel has the keyboard. A popup has no X window: the core draws the
//! menus inside the toplevel.
//!
//! The connection reads `MIT-MAGIC-COOKIE-1` from the authority file
//! (`XAUTHORITY`, or `.Xauthority` in the home folder). The keys come
//! from `GetKeyboardMapping`: the first keysym of a key, or the second
//! one with shift. The window manager closes the window with the
//! `WM_DELETE_WINDOW` protocol of the ICCCM. A frame comes 16 ms after
//! the last one, as the server gives no frame callback.
//!
//! The font render settings (ztk#2170) come from XSETTINGS (the property
//! `_XSETTINGS_SETTINGS` of the owner of the selection `_XSETTINGS_S0`)
//! and then from the `Xft` lines of the X resources (the property
//! `RESOURCE_MANAGER` of the root window), in `linux/xft.zig`. The scale
//! is the dpi divided by 96. A `PropertyNotify` of either property, a new
//! owner of the selection (the `MANAGER` message on the root), and the end
//! of the owner read the settings again. A new scale gives each window the
//! same logical size in the new device pixels and a `scale` event. Each
//! change gives an `appearance` event, and the core takes the anti-aliasing
//! and the hinting from `fontRender`. Less motion (ztk#68) is
//! `Gtk/EnableAnimations` of XSETTINGS, else the setting of the settings
//! portal, read once over the session bus. The sizes of the window and the positions of the pointer
//! are in device pixels on the wire and in logical pixels in the events.
//! The clipboard is the `CLIPBOARD` selection of the ICCCM, with text of
//! the targets `UTF8_STRING`, `STRING`, and `TEXT`. An unmapped window of
//! the class InputOnly owns the selection and receives the converted
//! data. The owner answers a `SelectionRequest` with a property on the
//! window of the requestor and a `SelectionNotify`. Data larger than one
//! request goes in parts with the `INCR` protocol: the requestor deletes
//! the property, and each `PropertyNotify` of the delete gets the next
//! part. A read sends `ConvertSelection` and waits up to one second for
//! each event of the answer, and keeps the other events for the poll.
//!
//! A cursor of a window (`-cursor`) comes from the first of these that
//! has the shape:
//!
//!   1. The cursor theme of the user (`linux/xcursor.zig`): the theme of
//!      `XCURSOR_THEME` or of `Xcursor.theme` in the X resources, at the
//!      size of `XCURSOR_SIZE`, of `Xcursor.size`, or 24 at the scale of
//!      the screen. Its image becomes a picture of the RENDER extension
//!      and a cursor of it (`CreateCursor` of RENDER).
//!   2. For `grab` and `grabbing`, the open and the closed hand of ztk
//!      (`cursor_art.zig`) at the size of the screen, the same way.
//!   3. A glyph of the cursor font of X (`OpenFont "cursor"` and
//!      `CreateGlyphCursor`), which each X server has. A server with no
//!      RENDER gets only these.
//!
//! Each cursor is made at its first use and kept until the connection
//! ends.
//!
//! A finger on a touch screen comes from the extension XInput 2.2, as a
//! `touch` event, so each finger has its own events (`gesture.zig`). A
//! server with no such version gives the first finger as a mouse. The server
//! gives no core events of a pointer for a finger that a client takes this
//! way. A touchpad has fingers too, and the server moves the pointer with
//! them, so only a device with the mode "direct" counts. A drag out of the
//! window to another app needs a button of the pointer, so a finger starts
//! none.
//!
//! The drops of other apps (ztk#62) follow XDND version 5
//! (`linux/xdnd.zig`). `dropTypes` puts `XdndAware` on a window that
//! takes drops, and deletes it when no kind is left. An `XdndEnter` gives
//! the types of the source. For each `XdndPosition`, `setDropTest` of the
//! core gives the types of the drop target at the point of
//! `TranslateCoordinates` from the root. A target of files gets the
//! uri-list, and a target of text gets a text type, else the uri-list as
//! text for links. The accept bit of the `XdndStatus` is 1 over such a
//! target and 0 elsewhere. The first position over a target gives the
//! `enter` drop event, each next one `over`, and the first one off it
//! `leave`. The DestroyNotify of the source ends the drag.
//!
//! `XdndDrop` sends ConvertSelection of `XdndSelection` and returns to the
//! event loop. The SelectionNotify, and each PropertyNotify of an `INCR`
//! transfer, read the data from a property of the window (`DropRead`).
//! The end gives the `drop` event and sends `XdndFinished`. A source with
//! no answer for five seconds, or with a DestroyNotify, gets a failed
//! `XdndFinished`, and the core gets `leave`. The target can also be gone
//! when the data is there, so `setDropTest` runs again before the end.
//!
//! `dragStart` runs a drag out of a window to its end. `sel_win` owns
//! `XdndSelection` and is the source of the messages, and the window
//! grabs the pointer and the keyboard. Each motion finds the window with
//! `XdndAware` under the pointer. The state of the drag is in
//! `linux/xdndsrc.zig`. `dragEvent` takes the events of the drag from
//! `handle`, and `drain` runs a step of the drag after each poll. The
//! core runs its event loop until the end (`DragPump`), so timers,
//! redraws, and the drop events go on, and a script can destroy the
//! window. The grab ends at the release, or with the UnmapNotify of the
//! window. A target of the same app gets
//! its data through the server too, and it answers a move with a move.
//! The cursor is a closed hand over a target that accepts the data, else
//! `not-allowed`. Escape ends the drag with no action.
//!
//! A screen reader reads the accessible nodes of the core through the
//! AT-SPI bridge of `atspi.zig`. The backend asks `org.a11y.Status` of the
//! session bus once, and with no reader it waits on that connection for the
//! signal of one (`readerCheck`). FocusIn and FocusOut give the active
//! window, but not the ones of a grab of the keyboard: a reader grabs its
//! own keys, and each of them would read the window again. `vWait` polls
//! the buses with the connection of the server, and `vPoll` reads them.
//!
//! The source of the protocol is the X Window System Protocol document
//! and the ICCCM and EWMH documents (docs/references/x11.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Wake = @import("../sys/wake.zig").Wake;
const linux = std.os.linux;
const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const numbers = @import("../base/num.zig");
const plat = @import("platform.zig");
const art = @import("cursor_art.zig");
const xcursor = @import("linux/xcursor.zig");
const xkb = @import("wl/xkb.zig");
const Event = event.Event;
const Mods = event.Mods;
const Window = plat.Window;
const Platform = plat.Platform;
const Frame = @import("../scene.zig").Frame;
const Target = @import("../render/thread.zig").Target;
const Atlas = @import("../text/atlas.zig").Atlas;
const cpuframe = @import("../render/cpuframe.zig");

pub const Options = struct {
    /// The value of DISPLAY, such as `:0`.
    display: []const u8,
    /// The authority file, or null for none.
    authority: ?[]const u8 = null,
    app_id: []const u8 = "ztk",
    /// The cursor theme (`XCURSOR_THEME`), its size in device pixels
    /// (`XCURSOR_SIZE`), its search path (`XCURSOR_PATH`), and the home
    /// folder for the default search path. Null for none.
    cursor_theme: ?[]const u8 = null,
    cursor_size: ?u32 = null,
    cursor_path: ?[]const u8 = null,
    home: ?[]const u8 = null,
    /// The address of the session bus (DBUS_SESSION_BUS_ADDRESS), for the
    /// setting for less motion of the settings portal. Null: none.
    bus_address: ?[]const u8 = null,
    /// ZTK_ACCESSIBILITY=1: the nodes go to the accessibility bus with no
    /// request of a reader.
    accessibility: bool = false,
};

const xft = @import("linux/xft.zig");
const dbus = @import("dbus.zig");
const sni = @import("sni.zig");
const xdnd = @import("linux/xdnd.zig");
const xdndsrc = @import("linux/xdndsrc.zig");
const portal = @import("portal.zig");
const atspi = @import("atspi.zig");
const FontSettings = @import("../text/fontrender.zig").Settings;

const Op = struct {
    const create_window = 1;
    const change_window_attributes = 2;
    const destroy_window = 4;
    const map_window = 8;
    const unmap_window = 10;
    const configure_window = 12;
    const intern_atom = 16;
    const change_property = 18;
    const delete_property = 19;
    const get_property = 20;
    const get_selection_owner = 23;
    const set_selection_owner = 22;
    const convert_selection = 24;
    const send_event = 25;
    const grab_pointer = 26;
    const ungrab_pointer = 27;
    const change_active_pointer_grab = 30;
    const grab_keyboard = 31;
    const ungrab_keyboard = 32;
    const query_pointer = 38;
    const create_gc = 55;
    const free_gc = 60;
    const put_image = 72;
    const get_keyboard_mapping = 101;
    const get_input_focus = 43;
    const translate_coordinates = 40;
    const open_font = 45;
    const create_pixmap = 53;
    const free_pixmap = 54;
    const create_cursor = 93;
    const create_glyph_cursor = 94;
    const poly_fill_rectangle = 70;
    const query_extension = 98;
};

/// The event mask of the window: keys, buttons, enter, leave, motion,
/// exposure, structure, focus, and properties (the data of a drop).
const event_mask: u32 = 0x1 | 0x2 | 0x4 | 0x8 | 0x10 | 0x20 | 0x40 | 0x8000 | 0x20000 | 0x200000 | property_change;
const frame_us: i64 = 16_000;
/// The event mask PropertyChange.
const property_change: u32 = 0x400000;
/// The event mask StructureNotify.
const structure_notify: u32 = 0x20000;
/// The size of one part of an `INCR` transfer.
const incr_part: usize = 64 * 1024;
/// The wait for each event of an answer to `ConvertSelection`.
const selection_wait_ms: i32 = 1000;
/// The wait for each part of the data of a drop, before the drop fails.
const drop_wait_us: i64 = 5_000_000;
/// The wait for the status of a target after the release of the button.
const status_wait_us: i64 = 2_000_000;
/// The wait for the end of a drop out of a window. Each request for the
/// data starts it again.
const finish_wait_us: i64 = 10_000_000;
/// The time limit from the drop to the end, also when the target goes on
/// reading the data.
const finish_total_us: i64 = 60_000_000;
/// The time that a requestor has for each part of an `INCR` transfer.
const transfer_wait_us: i64 = 10_000_000;
/// The largest data that a read of a selection keeps.
const max_clipboard: usize = 64 << 20;

/// The predefined atoms of the core protocol.
const atom_atom: u32 = 4;
const atom_string: u32 = 31;
const atom_window: u32 = 33;

/// The events of the grab of a drag: ButtonPress, ButtonRelease, and
/// PointerMotion.
const grab_mask: u32 = 0x4 | 0x8 | 0x40;

/// One `INCR` transfer to a requestor: the data and the bytes sent.
const Transfer = struct {
    requestor: u32,
    property: u32,
    typ: u32,
    data: []u8,
    sent: usize = 0,
    /// The data of a drag, so that a part that the target took counts as
    /// progress of the drop.
    drag: bool = false,
    deadline_us: i64,
};

/// The SelectionNotify event (31) of the wire, which the owner sends to
/// the requestor. A property of 0 (None) tells that there is no data.
fn selectionNotify(time: u32, requestor: u32, selection: u32, target: u32, property: u32) [32]u8 {
    var e: [32]u8 = @splat(0);
    e[0] = 31;
    std.mem.writeInt(u32, e[4..8], time, .little);
    std.mem.writeInt(u32, e[8..12], requestor, .little);
    std.mem.writeInt(u32, e[12..16], selection, .little);
    std.mem.writeInt(u32, e[16..20], target, .little);
    std.mem.writeInt(u32, e[20..24], property, .little);
    return e;
}

/// A ClientMessage of `_NET_WM_STATE` for the window manager (EWMH):
/// ACTION 1 adds the states A and B (0 for none), 0 removes them. The
/// source 1 is an application.
fn wmStateMessage(window: u32, net_wm_state: u32, action: u32, a: u32, b: u32) [32]u8 {
    var e: [32]u8 = @splat(0);
    e[0] = 33;
    e[1] = 32;
    std.mem.writeInt(u32, e[4..8], window, .little);
    std.mem.writeInt(u32, e[8..12], net_wm_state, .little);
    std.mem.writeInt(u32, e[12..16], action, .little);
    std.mem.writeInt(u32, e[16..20], a, .little);
    std.mem.writeInt(u32, e[20..24], b, .little);
    std.mem.writeInt(u32, e[24..28], 1, .little);
    return e;
}

/// The length of the next part of an `INCR` transfer. The last part is empty.
fn nextPart(total: usize, sent: usize) usize {
    return @min(total - sent, incr_part);
}

/// The data of a drop of the kind `kind`, from the bytes of the source:
/// the paths of files, or text. A uri-list with no file path gives its
/// URIs as text when the window takes text. The caller frees `data`.
fn dropData(gpa: std.mem.Allocator, kind: xdnd.Kind, raw: []const u8, want: plat.DropTypes) !struct { data: []u8, files: bool } {
    switch (kind) {
        .files => {
            const paths = try portal.uriListPaths(gpa, raw);
            if (paths.len > 0 or !want.text) return .{ .data = paths, .files = true };
            gpa.free(paths);
            return .{ .data = try portal.uriListText(gpa, raw), .files = false };
        },
        .urls => return .{ .data = try portal.uriListText(gpa, raw), .files = false },
        .text => return .{ .data = try gpa.dupe(u8, raw), .files = false },
    }
}

/// The X window of one toplevel.
const XWin = struct {
    owner: *X11,
    win: *Window,
    xid: u32,
    gc: u32,
    frame_wanted: bool = false,
    /// The state of `wm attributes` that the window manager has, as sent.
    state: plat.WindowState = .{},
    atlas: Atlas,
    /// The last frame in the form of the server (bytes B, G, R, X), for an expose.
    shown: []u8 = &.{},
    shown_w: u32 = 0,
    shown_h: u32 = 0,
    shown_buf: std.ArrayListUnmanaged(u8) = .empty,
    /// The frames of the back image (`cpuframe.Back.seq`) that `shown`
    /// and `spare` have, so a frame copies only the pixels that each lacks.
    shown_seq: u64 = 0,
    spare_seq: u64 = 0,
    /// The CPU frame: the last image and the damage of each frame, so a
    /// frame draws only what changed (`render/cpuframe.zig`).
    back: cpuframe.Back = .{},
    spare: std.ArrayListUnmanaged(u8) = .empty,
    /// The kinds of the drops of other apps, from `dropTypes`.
    drop_types: plat.DropTypes = .{},
    /// The place of the window on the screen. Null: the window moved, so
    /// the next `windowOrigin` asks the server.
    place: ?plat.Platform.WindowPlace = null,
    /// The least size of `wm minsize`, and the place of `wm geometry`:
    /// both are in the one property WM_NORMAL_HINTS.
    min: geom.Size = .{},
    asked: ?geom.Point = null,
    /// The title, for the screen readers.
    title: atspi.Title = .{},
};

/// A drop whose data is on its way: `XdndDrop` came, and `XdndFinished`
/// is not sent. The events of the poll advance it.
const DropRead = struct {
    xw: *XWin,
    source: u32,
    choice: xdnd.Choice,
    want: plat.DropTypes,
    /// The point of the drop, in logical pixels.
    at: [2]f32,
    /// The source sends the data in parts.
    incr: bool = false,
    data: std.ArrayListUnmanaged(u8) = .empty,
    /// The end of the wait for the next part.
    deadline_us: i64,
    /// The action that the source gets.
    action: u32,
};

/// The drag out of a window while it runs. The files are a
/// `text/uri-list`.
const DragOut = struct {
    uris: []const u8,
    text: []const u8,
    /// The window with the grab, or null when it is gone.
    xw: ?*XWin = null,
    allow_move: bool = false,
    src: xdndsrc.Source = .{ .atoms = .{}, .window = 0, .types = .{ 0, 0, 0 } },
    /// The button that holds the drag, or 0 before the grab.
    button: u8 = 0,
    down: bool = true,
    /// The last point that the source does not have yet.
    at: ?struct { x: i16, y: i16, state: u16 } = null,
    cursor: u32 = 0,
    /// The end of the wait for the target, after the release.
    deadline_us: i64 = 0,
    limit_us: i64 = 0,
    /// The buttons that were down at the start, as the bits of the state.
    held: u16 = 0,
    over: bool = false,
    /// The end of the drag ended one wait (`vWait`).
    woke: bool = false,
};

/// The window field of an event of the wire, or null for an event with none.
fn eventWindow(e: *const [32]u8) ?u32 {
    const at: usize = switch (e[0] & 0x7f) {
        // KeyPress to LeaveNotify: the field `event`.
        2...8 => 12,
        // FocusIn, FocusOut, Expose, ClientMessage.
        9, 10, 12, 33 => 4,
        // ConfigureNotify: the field `window`.
        22 => 8,
        // The record of a finger (`fingerRecord`).
        generic => 12,
        else => return null,
    };
    return std.mem.readInt(u32, e[at..][0..4], .little);
}

/// GenericEvent: the event of an extension, longer than 32 bytes.
const generic = 35;
/// XInput 2.2.
const xi = struct {
    const select_events = 46;
    const query_version = 47;
    const query_device = 48;
    const touch_begin = 18;
    const touch_update = 19;
    const touch_end = 20;
};

/// The event of a finger of XInput in 32 bytes, so that it waits in the same
/// lists as the other events: the kind at 1 (0 for an event of no use), the
/// time at 4, the finger at 8, the window at 12, the point in the window at
/// 16 and 20 as 16.16, and the device at 24.
fn fingerRecord(b: []const u8, opcode: u8) [32]u8 {
    var e: [32]u8 = @splat(0);
    e[0] = generic;
    if (b.len < 80 or b[1] != opcode) return e;
    const kind = std.mem.readInt(u16, b[8..10], .little);
    if (kind < xi.touch_begin or kind > xi.touch_end) return e;
    e[1] = @intCast(kind);
    e[4..12].* = b[12..20].*;
    e[12..16].* = b[24..28].*;
    e[16..24].* = b[40..48].*;
    e[24..26].* = b[52..54].*;
    return e;
}

/// True when the device `id` is a touch screen. `b` is the reply of
/// XIQueryDevice.
fn directTouch(b: []const u8, id: u16) bool {
    const rd = struct {
        fn f(d: []const u8, at: usize) u16 {
            return std.mem.readInt(u16, d[at..][0..2], .little);
        }
    }.f;
    if (b.len < 32) return false;
    var at: usize = 32;
    for (0..rd(b, 8)) |_| {
        if (at + 12 > b.len) return false;
        const mine = rd(b, at) == id;
        const classes = rd(b, at + 6);
        at += 12 + X11.pad4(rd(b, at + 8));
        for (0..classes) |_| {
            if (at + 8 > b.len) return false;
            // The class 8 is touch, and its mode 1 is direct.
            if (mine and rd(b, at) == 8) return b[at + 6] == 1;
            const len = @as(usize, rd(b, at + 2)) * 4;
            if (len < 8) return false;
            at += len;
        }
        if (mine) return false;
    }
    return false;
}

/// A finger on the screen. Its place in the list is its id in the events.
const Finger = struct { detail: u32, win: *Window, x: f32, y: f32 };

const SpinLock = struct {
    held: std.atomic.Value(bool) = .init(false),
    fn lock(l: *SpinLock) void {
        while (l.held.swap(true, .acquire)) std.atomic.spinLoopHint();
    }
    fn unlock(l: *SpinLock) void {
        l.held.store(false, .release);
    }
};

pub const X11 = struct {
    gpa: std.mem.Allocator,
    fd: i32,
    /// The wake of another thread (#827): `vWait` polls it with `fd`.
    wake: ?Wake = null,
    opts: Options,
    /// Guards the writes and the sequence number: the draw can run on the render thread.
    lock: SpinLock = .{},
    seq: u16 = 0,
    in: std.ArrayListUnmanaged(u8) = .empty,
    /// The events that a wait for a reply read, in their wire form.
    queued: std.ArrayListUnmanaged([32]u8) = .empty,
    xid_base: u32 = 0,
    xid_mask: u32 = 0,
    xid_next: u32 = 0,
    max_request: u32 = 65535,
    root: u32 = 0,
    root_visual: u32 = 0,
    root_depth: u8 = 0,
    min_key: u8 = 8,
    max_key: u8 = 255,
    per_key: u8 = 0,
    keysyms: []u32 = &.{},
    wm_protocols: u32 = 0,
    wm_delete: u32 = 0,
    net_wm_name: u32 = 0,
    net_wm_icon: u32 = 0,
    /// The atoms of the window states of EWMH.
    net_wm_state: u32 = 0,
    net_wm_state_fullscreen: u32 = 0,
    net_frame_extents: u32 = 0,
    net_wm_state_above: u32 = 0,
    net_wm_state_max_vert: u32 = 0,
    net_wm_state_max_horz: u32 = 0,
    utf8_string: u32 = 0,
    /// The windows. The first one is the main window.
    wins: std.ArrayListUnmanaged(*XWin) = .empty,
    clipboard: u32 = 0,
    targets: u32 = 0,
    text_atom: u32 = 0,
    incr: u32 = 0,
    /// The property of `sel_win` that receives converted data.
    sel_prop: u32 = 0,
    /// The unmapped window that owns the selection and receives its data.
    sel_win: u32 = 0,
    /// The text of the selection while this client owns it.
    sel_text: ?[]u8 = null,
    /// The time of the last event with a time, for SetSelectionOwner.
    last_time: u32 = 0,
    transfers: std.ArrayListUnmanaged(Transfer) = .empty,
    events: std.ArrayListUnmanaged(Event) = .empty,
    last_frame_us: i64 = 0,
    /// True after the connection ended.
    closed: bool = false,
    held: [256]bool = @splat(false),
    px: f32 = 0,
    py: f32 = 0,
    /// Device pixels for each logical pixel, from the dpi of `xft`.
    scale: f32 = 1,
    /// The font render settings of XSETTINGS over the X resources.
    xft: FontSettings = .{},
    /// The owner of the selection `_XSETTINGS_S0`, or 0.
    xsettings_owner: u32 = 0,
    /// Less motion from XSETTINGS (`Gtk/EnableAnimations`), or null.
    motion_xs: ?bool = null,
    /// Less motion from the settings portal, read once when XSETTINGS
    /// has none. Null: no portal or no setting.
    motion_bus: ?bool = null,
    motion_bus_read: bool = false,
    /// The atoms `_XSETTINGS_S0`, `_XSETTINGS_SETTINGS`, and `MANAGER`.
    xsettings_sel: u32 = 0,
    xsettings_prop: u32 = 0,
    manager: u32 = 0,
    /// The size of the screen in device pixels, from the connection setup.
    screen_px: geom.Size = .{ .w = 0, .h = 0 },
    /// The cursor of each shape, or 0 before its first use.
    cursors: [std.enums.values(plat.Cursor).len]u32 = @splat(0),
    /// The font `cursor`, or 0 before the first glyph cursor.
    cursor_font: u32 = 0,
    /// The major opcode of RENDER and its format ARGB32, once known.
    render: ?Render = null,
    render_missing: bool = false,
    /// The count of the X errors that `reply` read for another request.
    errors: u32 = 0,
    /// The atoms of XDND, and the drag of another app over a window:
    /// its source, its window, the types that it offers, and whether
    /// the core has an `enter` with no `leave`. `drop_data` is the data
    /// of the last drop. `dnd_action` is the action of the target.
    dnd: xdnd.Atoms = .{},
    dnd_source: u32 = 0,
    dnd_win: ?*XWin = null,
    dnd_offer: xdnd.Offer = .{},
    /// The drop target under the pointer: the type to read, the types of
    /// the target, and the last point, in logical pixels. With no type to
    /// read, the status has the accept bit 0.
    dnd_choice: ?xdnd.Choice = null,
    dnd_want: plat.DropTypes = .{},
    dnd_at: [2]f32 = .{ 0, 0 },
    dnd_action: u32 = 0,
    drop_test: ?plat.DropTest = null,
    dnd_inside: bool = false,
    drop_data: []u8 = &.{},
    drop_prev: []u8 = &.{},
    drop_read: ?DropRead = null,
    /// The drag out of a window while it runs.
    drag_out: ?DragOut = null,
    /// The opcode of XInput, or 0 with no version 2.2.
    xi_opcode: u8 = 0,
    fingers: [10]?Finger = @splat(null),
    /// The finger that came first, whose place the render thread follows.
    lead: ?usize = null,
    /// The last device that gave a finger, and whether it is a touch screen.
    touch_device: ?struct { id: u16, direct: bool } = null,
    /// An X error is expected, as another client can destroy its window:
    /// `reply` prints no line.
    quiet: bool = false,
    /// The accessible nodes of the core, and the bridge to the screen
    /// readers while one runs.
    access_hook: ?plat.AccessTree = null,
    a11y: ?*atspi.Bridge = null,
    /// The session bus, while no reader has asked for the nodes.
    status_bus: ?*dbus.Conn = null,
    /// The tray icons (StatusNotifierItem) with a connection of their own,
    /// after the first `trayCreate`: `status_bus` ends when a reader starts.
    tray: ?sni.Tray = null,
    tray_bus: ?*dbus.Conn = null,
    /// The window with the keyboard, or null.
    key_win: ?*Window = null,

    pub fn init(gpa: std.mem.Allocator, opts: Options) !*X11 {
        const fd = try connectDisplay(opts.display);
        errdefer _ = linux.close(fd);
        const x = try gpa.create(X11);
        errdefer gpa.destroy(x);
        x.* = .{ .gpa = gpa, .fd = fd, .opts = opts };
        try x.setup();
        try x.readKeymap();
        x.wm_protocols = try x.atom("WM_PROTOCOLS");
        x.wm_delete = try x.atom("WM_DELETE_WINDOW");
        x.net_wm_name = try x.atom("_NET_WM_NAME");
        x.utf8_string = try x.atom("UTF8_STRING");
        x.net_wm_icon = try x.atom("_NET_WM_ICON");
        x.net_wm_state = try x.atom("_NET_WM_STATE");
        x.net_wm_state_fullscreen = try x.atom("_NET_WM_STATE_FULLSCREEN");
        x.net_frame_extents = try x.atom("_NET_FRAME_EXTENTS");
        x.net_wm_state_above = try x.atom("_NET_WM_STATE_ABOVE");
        x.net_wm_state_max_vert = try x.atom("_NET_WM_STATE_MAXIMIZED_VERT");
        x.net_wm_state_max_horz = try x.atom("_NET_WM_STATE_MAXIMIZED_HORZ");
        x.xsettings_sel = try x.atom("_XSETTINGS_S0");
        x.xsettings_prop = try x.atom("_XSETTINGS_SETTINGS");
        x.manager = try x.atom("MANAGER");
        // The root: PropertyChange for RESOURCE_MANAGER, and
        // StructureNotify for the MANAGER message of a new owner.
        _ = try x.send(Op.change_window_attributes, 0, &.{ x.root, 0x800, property_change | structure_notify }, "");
        x.xft = x.readSettings();
        x.scale = scaleOf(x.xft);
        x.clipboard = try x.atom("CLIPBOARD");
        x.targets = try x.atom("TARGETS");
        x.text_atom = try x.atom("TEXT");
        x.incr = try x.atom("INCR");
        x.sel_prop = try x.atom("ZTK_SELECTION");
        inline for (@typeInfo(xdnd.Atoms).@"struct".field_names, 0..) |f, i| @field(x.dnd, f) = try x.atom(xdnd.names[i]);
        x.sel_win = x.newId();
        // An InputOnly window (class 2) of depth 0 and the visual of the
        // parent (0), with the event mask (0x800) PropertyChange.
        _ = try x.send(Op.create_window, 0, &.{ x.sel_win, x.root, 0, 1 | (1 << 16), 2 << 16, 0, 0x800, property_change }, "");
        x.xi_opcode = x.xinput() catch |e| if (e == error.Disconnected) return e else 0;
        x.wake = Wake.init();
        return x;
    }

    pub fn deinit(x: *X11) void {
        if (x.a11y) |b| b.deinit();
        if (x.status_bus) |bus| bus.deinit();
        if (x.tray) |*t| t.deinit();
        if (x.tray_bus) |bus| bus.deinit();
        _ = linux.close(x.fd);
        if (x.wake) |w| w.deinit();
        x.in.deinit(x.gpa);
        x.queued.deinit(x.gpa);
        x.events.deinit(x.gpa);
        x.gpa.free(x.keysyms);
        for (x.wins.items) |xw| x.freeWin(xw);
        x.wins.deinit(x.gpa);
        if (x.sel_text) |t| x.gpa.free(t);
        for (x.transfers.items) |tr| x.gpa.free(tr.data);
        x.transfers.deinit(x.gpa);
        x.gpa.free(x.drop_data);
        x.gpa.free(x.drop_prev);
        if (x.drop_read) |*r| r.data.deinit(x.gpa);
        x.gpa.destroy(x);
    }

    pub fn platform(x: *X11) Platform {
        return .{ .ptr = x, .vtable = &vtable, .live = true, .tray_menus = true };
    }

    const vtable: Platform.VTable = .{
        .name = "x11",
        .deinit = vDeinit,
        .screenSize = vScreenSize,
        .createWindow = vCreateWindow,
        .destroyWindow = vDestroyWindow,
        .setTitle = vSetTitle,
        .setVisible = vSetVisible,
        .setIcon = vSetIcon,
        .requestSize = vRequestSize,
        .setMinSize = vSetMinSize,
        .windowOrigin = vWindowOrigin,
        .moveWindow = vMoveWindow,
        .requestFrame = vRequestFrame,
        .wait = vWait,
        .wake = vWake,
        .poll = vPoll,
        .nowUs = vNowUs,
        .target = vTarget,
        .external_images = true,
        .lcd_text = true,
        .clipboardSet = vClipboardSet,
        .clipboardGet = vClipboardGet,
        .setCursor = vSetCursor,
        .setWindowState = vSetWindowState,
        .fontRender = vFontRender,
        .reducedMotion = vReducedMotion,
        .dropTypes = vDropTypes,
        .setDropTest = vSetDropTest,
        .dragStart = vDragStart,
        .setAccessTree = vSetAccessTree,
        .accessFocus = vAccessFocus,
        .accessChanged = vAccessChanged,
        .announce = vAnnounce,
        .trayCreate = vTrayCreate,
        .traySet = vTraySet,
        .trayDrop = vTrayDrop,
        .menuSet = vMenuSet,
        .menuEntrySet = vMenuEntrySet,
        .menuDrop = vMenuDrop,
    };

    /// The size of the screen in logical pixels (ztk#1482).
    fn vScreenSize(ptr: *anyopaque) ?geom.Size {
        const x = self(ptr);
        if (x.screen_px.w <= 0 or x.screen_px.h <= 0) return null;
        return .{ .w = x.logical(@intCast(x.screen_px.w)), .h = x.logical(@intCast(x.screen_px.h)) };
    }

    fn self(ptr: *anyopaque) *X11 {
        return @ptrCast(@alignCast(ptr));
    }

    // ---- The connection ----

    fn connectDisplay(display: []const u8) !i32 {
        // ":N" or ":N.S": the socket /tmp/.X11-unix/XN.
        const colon = std.mem.lastIndexOfScalar(u8, display, ':') orelse return error.BadDisplay;
        if (colon != 0) return error.BadDisplay;
        var num = display[1..];
        if (std.mem.indexOfScalar(u8, num, '.')) |d| num = num[0..d];
        _ = std.fmt.parseInt(u32, num, 10) catch return error.BadDisplay;
        var addr: linux.sockaddr.un = .{ .path = @splat(0) };
        const path = std.fmt.bufPrint(&addr.path, "/tmp/.X11-unix/X{s}", .{num}) catch return error.BadDisplay;
        const rc = linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0);
        if (isErr(rc)) return error.ConnectFailed;
        const fd: i32 = @intCast(rc);
        const len: linux.socklen_t = @intCast(@sizeOf(linux.sa_family_t) + path.len + 1);
        if (isErr(linux.connect(fd, &addr, len))) {
            _ = linux.close(fd);
            return error.ConnectFailed;
        }
        return fd;
    }

    fn isErr(rc: usize) bool {
        return @as(isize, @bitCast(rc)) < 0;
    }

    fn writeAll(x: *X11, b: []const u8) !void {
        var off: usize = 0;
        while (off < b.len) {
            const rc = linux.write(x.fd, b[off..].ptr, b.len - off);
            if (isErr(rc)) {
                if (linux.errno(rc) == .INTR) continue;
                return error.Disconnected;
            }
            off += rc;
        }
    }

    /// Reads at least `n` bytes into `in`. A timeout of -1 waits with no limit.
    fn fill(x: *X11, n: usize, timeout_ms: i32) !bool {
        while (x.in.items.len < n) {
            var pfd = [1]linux.pollfd{.{ .fd = x.fd, .events = linux.POLL.IN, .revents = 0 }};
            const r = linux.poll(&pfd, 1, timeout_ms);
            if (@as(isize, @bitCast(r)) <= 0) return false;
            var buf: [8192]u8 = undefined;
            const rc = linux.read(x.fd, &buf, buf.len);
            if (isErr(rc) or rc == 0) return error.Disconnected;
            try x.in.appendSlice(x.gpa, buf[0..rc]);
        }
        return true;
    }

    fn consume(x: *X11, n: usize) void {
        const rest = x.in.items.len - n;
        std.mem.copyForwards(u8, x.in.items[0..rest], x.in.items[n..]);
        x.in.items.len = rest;
    }

    /// Takes the first event from `in`, which has 32 bytes at least.
    fn takeEvent(x: *X11) ![32]u8 {
        if (x.in.items[0] != generic) {
            const e = x.in.items[0..32].*;
            x.consume(32);
            return e;
        }
        const n = 32 + @as(usize, std.mem.readInt(u32, x.in.items[4..8], .little)) * 4;
        if (!try x.fill(n, 5000)) return error.Timeout;
        const e = fingerRecord(x.in.items[0..n], x.xi_opcode);
        x.consume(n);
        return e;
    }

    // ---- The fingers of a touch screen (XInput 2.2) ----

    /// The opcode of XInput, or 0 when the server has no touch events.
    fn xinput(x: *X11) !u8 {
        const name = "XInputExtension";
        const q = try x.reply(try x.send(Op.query_extension, 0, &.{name.len}, name));
        defer x.gpa.free(q);
        if (q[8] == 0) return 0;
        const v = try x.reply(try x.send(q[9], xi.query_version, &.{2 | (2 << 16)}, ""));
        defer x.gpa.free(v);
        const major = std.mem.readInt(u16, v[8..10], .little);
        const minor = std.mem.readInt(u16, v[10..12], .little);
        return if (major > 2 or (major == 2 and minor >= 2)) q[9] else 0;
    }

    /// Asks for the fingers of all master devices (1) in a window.
    fn selectFingers(x: *X11, xid: u32) void {
        if (x.xi_opcode == 0) return;
        const mask = 1 << xi.touch_begin | 1 << xi.touch_update | 1 << xi.touch_end;
        _ = x.send(x.xi_opcode, xi.select_events, &.{ xid, 1, 1 | (1 << 16), mask }, "") catch {};
    }

    fn isTouchScreen(x: *X11, device_id: u16) bool {
        if (x.touch_device) |d| if (d.id == device_id) return d.direct;
        const r = x.reply(x.send(x.xi_opcode, xi.query_device, &.{device_id}, "") catch return false) catch return false;
        defer x.gpa.free(r);
        const direct = directTouch(r, device_id);
        x.touch_device = .{ .id = device_id, .direct = direct };
        return direct;
    }

    fn fingerEvent(x: *X11, e: *const [32]u8) void {
        if (e[1] == 0) return;
        x.last_time = rd32(e, 4);
        const detail = rd32(e, 8);
        const px = @as(f32, @floatFromInt(@as(i32, @bitCast(rd32(e, 16))))) / 65536 / x.scale;
        const py = @as(f32, @floatFromInt(@as(i32, @bitCast(rd32(e, 20))))) / 65536 / x.scale;
        if (e[1] == xi.touch_begin) {
            const xid = rd32(e, 12);
            if (!x.isTouchScreen(std.mem.readInt(u16, e[24..26], .little))) return;
            const xw = x.winById(xid) orelse return;
            const i = for (x.fingers, 0..) |f, i| {
                if (f == null) break i;
            } else return;
            x.fingers[i] = .{ .detail = detail, .win = xw.win, .x = px, .y = py };
            if (x.lead == null) x.lead = i;
            x.pushFinger(i, .began);
            return;
        }
        const i = for (x.fingers, 0..) |f, i| {
            if (f != null and f.?.detail == detail) break i;
        } else return;
        const f = &x.fingers[i].?;
        f.x = px;
        f.y = py;
        x.pushFinger(i, if (e[1] == xi.touch_end) .ended else .moved);
    }

    /// Sends the event of a finger. The last one frees its place.
    fn pushFinger(x: *X11, i: usize, phase: event.TouchPhase) void {
        const f = x.fingers[i].?;
        const over = phase == .ended or phase == .cancelled;
        if (x.lead == i) {
            x.px = f.x;
            x.py = f.y;
            f.win.feedPointer(f.x, f.y);
            if (over) x.lead = null;
        }
        if (over) x.fingers[i] = null;
        x.push(.{ .touch = .{ .window = f.win, .id = @intCast(i), .phase = phase, .x = f.x, .y = f.y, .time_ms = timeMs() } });
    }

    /// Cancels the fingers of a window that goes away.
    fn dropFingers(x: *X11, win: *Window) void {
        for (x.fingers, 0..) |f, i| if (f != null and f.?.win == win) x.pushFinger(i, .cancelled);
    }

    /// The connection setup, with the cookie of the authority file.
    fn setup(x: *X11) !void {
        var cookie: [16]u8 = undefined;
        const have = x.readCookie(&cookie);
        const name = "MIT-MAGIC-COOKIE-1";
        var req: [12 + 20 + 16]u8 = @splat(0);
        req[0] = 'l';
        std.mem.writeInt(u16, req[2..4], 11, .little);
        var n: usize = 12;
        if (have) {
            std.mem.writeInt(u16, req[6..8], name.len, .little);
            std.mem.writeInt(u16, req[8..10], 16, .little);
            @memcpy(req[12..][0..name.len], name);
            @memcpy(req[32..48], &cookie);
            n = 48;
        }
        try x.writeAll(req[0..n]);
        if (!try x.fill(8, 5000)) return error.Timeout;
        const extra = @as(usize, std.mem.readInt(u16, x.in.items[6..8], .little)) * 4;
        if (!try x.fill(8 + extra, 5000)) return error.Timeout;
        defer x.consume(8 + extra);
        const d = x.in.items[8 .. 8 + extra];
        if (x.in.items[0] != 1) {
            const why_len = x.in.items[1];
            std.debug.print("ztk: the X server refused the connection: {s}\n", .{d[0..@min(why_len, d.len)]});
            return error.Refused;
        }
        x.xid_base = std.mem.readInt(u32, d[4..8], .little);
        x.xid_mask = std.mem.readInt(u32, d[8..12], .little);
        const vendor_len = std.mem.readInt(u16, d[16..18], .little);
        x.max_request = std.mem.readInt(u16, d[18..20], .little);
        const formats = d[21];
        x.min_key = d[26];
        x.max_key = d[27];
        const screen = d[32 + pad4(vendor_len) + @as(usize, formats) * 8 ..];
        x.root = std.mem.readInt(u32, screen[0..4], .little);
        x.root_visual = std.mem.readInt(u32, screen[32..36], .little);
        x.root_depth = screen[38];
        x.screen_px = screenPixels(screen);
        if (x.root_depth != 24 and x.root_depth != 32) return error.UnsupportedDepth;
    }

    fn pad4(n: usize) usize {
        return (n + 3) & ~@as(usize, 3);
    }

    /// The cookie of the display in the authority file.
    fn readCookie(x: *X11, out: *[16]u8) bool {
        const path = x.opts.authority orelse return false;
        var pbuf: [4096]u8 = undefined;
        if (path.len >= pbuf.len) return false;
        @memcpy(pbuf[0..path.len], path);
        pbuf[path.len] = 0;
        const rc = linux.open(pbuf[0..path.len :0], .{ .CLOEXEC = true }, 0);
        if (isErr(rc)) return false;
        const fd: i32 = @intCast(rc);
        defer _ = linux.close(fd);
        var buf: [16384]u8 = undefined;
        var len: usize = 0;
        while (len < buf.len) {
            const n = linux.read(fd, buf[len..].ptr, buf.len - len);
            if (isErr(n) or n == 0) break;
            len += n;
        }
        var num = x.opts.display[1..];
        if (std.mem.indexOfScalar(u8, num, '.')) |d| num = num[0..d];
        var r: usize = 0;
        while (r + 2 <= len) {
            r += 2; // family
            var fields: [4][]const u8 = undefined;
            for (&fields) |*fld| {
                if (r + 2 > len) return false;
                const l = std.mem.readInt(u16, buf[r..][0..2], .big);
                r += 2;
                if (r + l > len) return false;
                fld.* = buf[r .. r + l];
                r += l;
            }
            // address, number, name, data. An empty number fits each display.
            if ((fields[1].len == 0 or std.mem.eql(u8, fields[1], num)) and std.mem.eql(u8, fields[2], "MIT-MAGIC-COOKIE-1") and fields[3].len == 16) {
                @memcpy(out, fields[3]);
                return true;
            }
        }
        return false;
    }

    fn newId(x: *X11) u32 {
        const id = x.xid_base | (x.xid_next & x.xid_mask);
        x.xid_next += 1;
        return id;
    }

    /// Sends a request: the opcode, the byte of data, and the words. Gives its sequence number.
    fn send(x: *X11, op: u8, data: u8, words: []const u32, tail: []const u8) !u16 {
        x.lock.lock();
        defer x.lock.unlock();
        const len = 1 + words.len + pad4(tail.len) / 4;
        var head: [4]u8 = .{ op, data, 0, 0 };
        std.mem.writeInt(u16, head[2..4], @intCast(len), .little);
        try x.writeAll(&head);
        try x.writeAll(std.mem.sliceAsBytes(words));
        try x.writeAll(tail);
        const zeros: [3]u8 = @splat(0);
        try x.writeAll(zeros[0 .. pad4(tail.len) - tail.len]);
        x.seq +%= 1;
        return x.seq;
    }

    /// Reads until the reply of `seq`, and keeps the events that come before it.
    /// The caller frees the reply.
    fn reply(x: *X11, seq: u16) ![]u8 {
        while (true) {
            if (!try x.fill(32, 5000)) return error.Timeout;
            const kind = x.in.items[0];
            const s = std.mem.readInt(u16, x.in.items[2..4], .little);
            if (kind == 1) {
                const n = 32 + @as(usize, std.mem.readInt(u32, x.in.items[4..8], .little)) * 4;
                if (!try x.fill(n, 5000)) return error.Timeout;
                const r = try x.gpa.dupe(u8, x.in.items[0..n]);
                x.consume(n);
                if (s == seq) return r;
                x.gpa.free(r);
            } else if (kind == 0) {
                const code = x.in.items[1];
                x.consume(32);
                if (s == seq) {
                    if (!x.quiet) std.debug.print("ztk: X error {d} for request {d}\n", .{ code, s });
                    return error.XError;
                }
                x.errors +%= 1;
            } else {
                try x.queued.append(x.gpa, try x.takeEvent());
            }
        }
    }

    fn atom(x: *X11, name: []const u8) !u32 {
        const seq = try x.send(Op.intern_atom, 0, &.{@intCast(name.len)}, name);
        const r = try x.reply(seq);
        defer x.gpa.free(r);
        return std.mem.readInt(u32, r[8..12], .little);
    }

    fn readKeymap(x: *X11) !void {
        const count: u32 = @as(u32, x.max_key) - x.min_key + 1;
        const seq = try x.send(Op.get_keyboard_mapping, 0, &.{@as(u32, x.min_key) | (count << 8)}, "");
        const r = try x.reply(seq);
        defer x.gpa.free(r);
        x.per_key = r[1];
        const n = (r.len - 32) / 4;
        x.keysyms = try x.gpa.alloc(u32, n);
        for (x.keysyms, 0..) |*k, i| k.* = std.mem.readInt(u32, r[32 + i * 4 ..][0..4], .little);
    }

    /// The font render settings: XSETTINGS over the `Xft` lines of the
    /// X resources. It also selects the events of a new owner of the
    /// selection `_XSETTINGS_S0`.
    fn readSettings(x: *X11) FontSettings {
        var res: FontSettings = .{};
        if (x.resources()) |r| {
            defer x.gpa.free(r);
            res = xft.fromResources(r[32..]);
        }
        const owner = x.selectionOwner(x.xsettings_sel);
        if (owner != x.xsettings_owner) {
            x.xsettings_owner = owner;
            // PropertyChange for the settings, StructureNotify for its end.
            if (owner != 0) _ = x.send(Op.change_window_attributes, 0, &.{ owner, 0x800, property_change | structure_notify }, "") catch {};
        }
        x.motion_xs = null;
        if (owner == 0) return res;
        // GetProperty of any type (0).
        const seq = x.send(Op.get_property, 0, &.{ owner, x.xsettings_prop, 0, 0, 1 << 16 }, "") catch return res;
        const r = x.reply(seq) catch return res;
        defer x.gpa.free(r);
        const n = std.mem.readInt(u32, r[16..20], .little);
        if (r[1] != 8 or 32 + @as(usize, n) > r.len) return res;
        x.motion_xs = xft.reducedMotion(r[32..][0..n]);
        return xft.fromXsettings(r[32..][0..n]).over(res);
    }

    /// The owner of a selection, or 0.
    fn selectionOwner(x: *X11, sel: u32) u32 {
        const seq = x.send(Op.get_selection_owner, 0, &.{sel}, "") catch return 0;
        const r = x.reply(seq) catch return 0;
        defer x.gpa.free(r);
        return std.mem.readInt(u32, r[8..12], .little);
    }

    fn scaleOf(s: FontSettings) f32 {
        return if (s.dpi) |d| d / 96 else 1;
    }

    /// Reads the settings again after a change of a source. A new scale
    /// keeps the logical size of each window; each change gives an
    /// `appearance` event.
    fn settingsChanged(x: *X11) void {
        const motion = x.motion_xs;
        const now = x.readSettings();
        if (std.meta.eql(now, x.xft) and motion == x.motion_xs) return;
        x.xft = now;
        const scale = scaleOf(now);
        if (scale != x.scale) {
            x.scale = scale;
            for (x.wins.items) |xw| {
                xw.win.scale = scale;
                _ = x.send(Op.configure_window, 0, &.{ xw.xid, 0x4 | 0x8, x.device(xw.win.size.w), x.device(xw.win.size.h) }, "") catch {};
                x.push(.{ .scale = .{ .window = xw.win, .scale = scale } });
            }
        }
        if (x.wins.items.len > 0) x.push(.{ .appearance = .{ .window = x.wins.items[0].win } });
    }

    /// Less motion: `Gtk/EnableAnimations` of XSETTINGS, which changes
    /// live, else the settings portal, read once over the session bus
    /// within 500 ms.
    fn vReducedMotion(ptr: *anyopaque) bool {
        const x = self(ptr);
        if (x.motion_xs) |v| return v;
        if (!x.motion_bus_read) {
            x.motion_bus_read = true;
            // At most 500 ms: a bus that never answers gives the default.
            var budget: dbus.Budget = .{};
            const end = budget.begin().?;
            if (x.opts.bus_address) |addr| if (dbus.Conn.connectWith(x.gpa, addr, .{ .deadline_us = end })) |bus| {
                defer bus.deinit();
                bus.deadline_us = end;
                x.motion_bus = portal.reducedMotion(x.gpa, bus);
            } else |_| {};
        }
        return x.motion_bus orelse false;
    }

    fn vFontRender(ptr: *anyopaque) FontSettings {
        return self(ptr).xft;
    }

    /// A logical length in device pixels, at least 1.
    fn device(x: *X11, v: i32) u32 {
        return @intFromFloat(@max(@round(@as(f32, @floatFromInt(v)) * x.scale), 1));
    }

    /// A device length in logical pixels.
    fn logical(x: *X11, v: u16) i32 {
        return @intFromFloat(@round(@as(f32, @floatFromInt(v)) / x.scale));
    }

    fn keysym(x: *X11, code: u8, state: u16) u32 {
        if (code < x.min_key or x.per_key == 0) return 0;
        const at = @as(usize, code - x.min_key) * x.per_key;
        if (at + x.per_key > x.keysyms.len) return 0;
        const syms = x.keysyms[at .. at + x.per_key];
        const lower = syms[0];
        const upper = if (x.per_key > 1 and syms[1] != 0) syms[1] else lower;
        const shift = state & 1 != 0;
        const lock = state & 2 != 0;
        if (lower >= 'a' and lower <= 'z' and upper == lower) return if (shift != lock) lower - 32 else lower;
        if (lower >= 'a' and lower <= 'z') return if (shift != lock) upper else lower;
        return if (shift) upper else lower;
    }

    // ---- The window ----

    fn xwinOf(win: *Window) *XWin {
        return @ptrCast(@alignCast(win.impl.?));
    }

    /// The window of an X window id.
    fn winById(x: *X11, id: u32) ?*XWin {
        for (x.wins.items) |xw| if (xw.xid == id) return xw;
        return null;
    }

    fn vCreateWindow(ptr: *anyopaque, opts: plat.WindowOptions) anyerror!*Window {
        const x = self(ptr);
        if (opts.popup != null) return error.NoPopups;
        const win = try x.gpa.create(Window);
        errdefer x.gpa.destroy(win);
        win.* = .{ .size = opts.size, .scale = x.scale };
        const xw = try x.gpa.create(XWin);
        errdefer x.gpa.destroy(xw);
        xw.* = .{ .owner = x, .win = win, .xid = x.newId(), .gc = x.newId(), .atlas = Atlas.init(x.gpa) };
        errdefer xw.atlas.deinit();
        win.impl = xw;
        // Value mask: the background pixel (0x2) and the event mask (0x800).
        _ = try x.send(Op.create_window, x.root_depth, &.{
            xw.xid,      x.root,
            0,           x.device(opts.size.w) | (x.device(opts.size.h) << 16),
            // Border 0, class InputOutput (1).
            1 << 16,     x.root_visual,
            0x2 | 0x800, 0xffffff,
            event_mask,
        }, "");
        x.selectFingers(xw.xid);
        _ = try x.send(Op.create_gc, 0, &.{ xw.gc, xw.xid, 0 }, "");
        // WM_PROTOCOLS (type ATOM = 4, format 32) with WM_DELETE_WINDOW.
        try x.property(xw.xid, x.wm_protocols, 4, 32, std.mem.asBytes(&x.wm_delete));
        // WM_CLASS (67), type STRING (31): the instance and the class.
        var class: [128]u8 = undefined;
        const c = std.fmt.bufPrint(&class, "{s}\x00{s}\x00", .{ x.opts.app_id, x.opts.app_id }) catch "ztk\x00ztk\x00";
        try x.property(xw.xid, 67, 31, 8, c);
        try x.wins.append(x.gpa, xw);
        vSetTitle(ptr, win, if (opts.title.len > 0) opts.title else "ztk");
        _ = x.send(Op.map_window, 0, &.{xw.xid}, "") catch {};
        return win;
    }

    /// ChangeProperty with the mode Replace.
    fn property(x: *X11, xid: u32, prop: u32, typ: u32, format: u8, data: []const u8) !void {
        const units: u32 = @intCast(data.len / (format / 8));
        _ = try x.send(Op.change_property, 0, &.{ xid, prop, typ, format, units }, data);
    }

    /// Destroys the X window and its graphics context, and drops the
    /// queued events of the window.
    /// `wm withdraw` unmaps the window, and `wm deiconify` maps it again.
    fn vSetVisible(ptr: *anyopaque, win: *Window, on: bool) void {
        const x = self(ptr);
        const xw = xwinOf(win);
        if (!on) x.dropFingers(win);
        _ = x.send(if (on) Op.map_window else Op.unmap_window, 0, &.{xw.xid}, "") catch {};
    }

    fn vDestroyWindow(ptr: *anyopaque, win: *Window) void {
        const x = self(ptr);
        const xw = xwinOf(win);
        if (x.a11y) |b| b.closed(win);
        if (x.key_win == win) x.key_win = null;
        // The events of the window go too, below.
        x.dropFingers(win);
        for (x.wins.items, 0..) |o, i| if (o == xw) {
            _ = x.wins.orderedRemove(i);
            break;
        };
        if (x.drag_out) |*d| if (d.xw == xw) x.dragWindowGone(d);
        if (x.dnd_win == xw) {
            x.dnd_source = 0;
            x.dnd_win = null;
        }
        if (x.drop_read) |r| if (r.xw == xw) x.dropDone(false);
        var i: usize = 0;
        while (i < x.events.items.len) {
            if (x.events.items[i].window() == win) _ = x.events.orderedRemove(i) else i += 1;
        }
        _ = x.send(Op.free_gc, 0, &.{xw.gc}, "") catch {};
        _ = x.send(Op.destroy_window, 0, &.{xw.xid}, "") catch {};
        x.freeWin(xw);
    }

    fn freeWin(x: *X11, xw: *XWin) void {
        xw.atlas.deinit();
        xw.shown_buf.deinit(x.gpa);
        xw.spare.deinit(x.gpa);
        xw.back.deinit(x.gpa);
        x.gpa.destroy(xw.win);
        x.gpa.destroy(xw);
    }

    fn vDeinit(ptr: *anyopaque) void {
        self(ptr).deinit();
    }

    fn vSetTitle(ptr: *anyopaque, win: *Window, title: []const u8) void {
        const x = self(ptr);
        const id = xwinOf(win).xid;
        xwinOf(win).title.set(title);
        if (x.a11y) |b| b.changed(win);
        x.property(id, x.net_wm_name, x.utf8_string, 8, title) catch {};
        // WM_NAME (39) of type STRING (31), for an old window manager.
        x.property(id, 39, 31, 8, title) catch {};
    }

    /// `_NET_WM_ICON` of EWMH, type CARDINAL (6), format 32: for each
    /// image the width, the height, and one word for each pixel, with
    /// alpha in the top byte and then red, green, and blue. A request has
    /// at most `max_request` words, so the data goes in parts: the first
    /// part replaces the property and each next part appends to it.
    fn vSetIcon(ptr: *anyopaque, win: *Window, icons: []const plat.TrayIcon, _: bool) void {
        const x = self(ptr);
        if (icons.len == 0) return;
        const id = xwinOf(win).xid;
        var n: usize = 0;
        for (icons) |ic| n += 2 + @as(usize, ic.width) * ic.height;
        const data = x.gpa.alloc(u32, n) catch return;
        defer x.gpa.free(data);
        var k: usize = 0;
        for (icons) |ic| {
            data[k] = ic.width;
            data[k + 1] = ic.height;
            k += 2;
            const count = @as(usize, ic.width) * ic.height;
            for (0..count) |i| {
                const px = ic.pixels[i * 4 ..][0..4];
                data[k + i] = @as(u32, px[3]) << 24 | @as(u32, px[0]) << 16 | @as(u32, px[1]) << 8 | px[2];
            }
            k += count;
        }
        // The request has 6 words before the data.
        const part: usize = @min(x.max_request, 65535) - 6;
        var at: usize = 0;
        var mode: u8 = 0;
        while (at < n) : (mode = 2) {
            const end = @min(n, at + part);
            const units: u32 = @intCast(end - at);
            _ = x.send(Op.change_property, mode, &.{ id, x.net_wm_icon, 6, 32, units }, std.mem.sliceAsBytes(data[at..end])) catch return;
            at = end;
        }
    }

    fn vRequestSize(ptr: *anyopaque, win: *Window, size: geom.Size) void {
        const x = self(ptr);
        if (win.size.w == size.w and win.size.h == size.h) return;
        win.size = size;
        // ConfigureWindow with the width (0x4) and the height (0x8).
        _ = x.send(Op.configure_window, 0, &.{ xwinOf(win).xid, 0x4 | 0x8, x.device(size.w), x.device(size.h) }, "") catch {};
        x.events.append(x.gpa, .{ .resize = .{ .window = win, .size = size } }) catch {};
    }

    fn vSetMinSize(ptr: *anyopaque, win: *Window, size: geom.Size) void {
        const xw = xwinOf(win);
        xw.min = size;
        self(ptr).sizeHints(xw);
    }

    /// WM_NORMAL_HINTS (40) of type WM_SIZE_HINTS (41): 18 words, the
    /// flags first. PMinSize (16) has the least size. USPosition (1) says
    /// that the script chose the place, so the window manager does not
    /// choose another one.
    fn sizeHints(x: *X11, xw: *const XWin) void {
        var hints: [18]u32 = @splat(0);
        hints[0] = 16;
        if (xw.asked) |p| {
            hints[0] |= 1;
            hints[1] = @bitCast(x.deviceAt(p.x));
            hints[2] = @bitCast(x.deviceAt(p.y));
        }
        hints[5] = if (xw.min.w > 0) x.device(xw.min.w) else 0;
        hints[6] = if (xw.min.h > 0) x.device(xw.min.h) else 0;
        x.property(xw.xid, 40, 41, 32, std.mem.sliceAsBytes(&hints)) catch {};
    }

    /// A coordinate on the screen in device pixels. It can be negative.
    fn deviceAt(x: *X11, v: i32) i32 {
        return numbers.pxRound(@as(f64, @floatFromInt(v)) * x.scale);
    }
    fn logicalAt(x: *X11, v: i32) i32 {
        return numbers.pxRound(@as(f64, @floatFromInt(v)) / x.scale);
    }

    /// Moves the frame of a window. The window manager puts the top left
    /// corner of its frame at the place, as the gravity is NorthWest.
    fn vMoveWindow(ptr: *anyopaque, win: *Window, frame: geom.Point) void {
        const x = self(ptr);
        const xw = xwinOf(win);
        const was = vWindowOrigin(ptr, win);
        xw.asked = frame;
        x.sizeHints(xw);
        // ConfigureWindow with the place, x (0x1) and y (0x2).
        _ = x.send(Op.configure_window, 0, &.{ xw.xid, 0x1 | 0x2, @bitCast(x.deviceAt(frame.x)), @bitCast(x.deviceAt(frame.y)) }, "") catch return;
        // The place is right for the script at once. The window manager
        // answers later, with a ConfigureNotify, also when it refuses.
        if (was) |o| xw.place = .{ .frame = frame, .client = .{ .x = frame.x +| (o.client.x -| o.frame.x), .y = frame.y +| (o.client.y -| o.frame.y) } };
    }

    /// The place of the client area from the server, and of the frame from
    /// `_NET_FRAME_EXTENTS` of the window manager. With no window manager,
    /// the two are the same.
    fn vWindowOrigin(ptr: *anyopaque, win: *Window) ?plat.Platform.WindowPlace {
        const x = self(ptr);
        const xw = xwinOf(win);
        if (xw.place) |p| return p;
        const seq = x.send(Op.translate_coordinates, 0, &.{ xw.xid, x.root, 0 }, "") catch return null;
        const r = x.reply(seq) catch return null;
        defer x.gpa.free(r);
        const at = [2]i32{ std.mem.readInt(i16, r[12..14], .little), std.mem.readInt(i16, r[14..16], .little) };
        const e = x.frameExtents(xw.xid);
        xw.place = .{
            .client = .{ .x = x.logicalAt(at[0]), .y = x.logicalAt(at[1]) },
            .frame = .{ .x = x.logicalAt(at[0] -| e[0]), .y = x.logicalAt(at[1] -| e[1]) },
        };
        return xw.place;
    }

    /// The width of the left border and the height of the title bar that
    /// the window manager draws, in device pixels.
    fn frameExtents(x: *X11, xid: u32) [2]i32 {
        // Type CARDINAL (6): left, right, top, and bottom.
        const seq = x.send(Op.get_property, 0, &.{ xid, x.net_frame_extents, 6, 0, 4 }, "") catch return .{ 0, 0 };
        const r = x.reply(seq) catch return .{ 0, 0 };
        defer x.gpa.free(r);
        if (r[1] != 32 or r.len < 48) return .{ 0, 0 };
        const left = std.mem.readInt(u32, r[32..36], .little);
        const top = std.mem.readInt(u32, r[40..44], .little);
        return if (left > 4096 or top > 4096) .{ 0, 0 } else .{ @intCast(left), @intCast(top) };
    }

    /// Full screen, maximized, and topmost through the window manager, as
    /// EWMH asks: the property `_NET_WM_STATE` of the window, which the
    /// window manager reads when it maps the window, and a ClientMessage
    /// to the root window for each state that changes after the map.
    fn vSetWindowState(ptr: *anyopaque, win: *Window, s: plat.WindowState) void {
        const x = self(ptr);
        const xw = xwinOf(win);
        var list: [4]u32 = undefined;
        var n: usize = 0;
        if (s.fullscreen) {
            list[n] = x.net_wm_state_fullscreen;
            n += 1;
        }
        if (s.zoomed) {
            list[n] = x.net_wm_state_max_vert;
            list[n + 1] = x.net_wm_state_max_horz;
            n += 2;
        }
        if (s.topmost) {
            list[n] = x.net_wm_state_above;
            n += 1;
        }
        // ATOM (4), format 32.
        x.property(xw.xid, x.net_wm_state, 4, 32, std.mem.sliceAsBytes(list[0..n])) catch {};
        // SubstructureNotify and SubstructureRedirect, with no propagation.
        const mask: u32 = 0x80000 | 0x100000;
        if (s.fullscreen != xw.state.fullscreen) {
            const ev = wmStateMessage(xw.xid, x.net_wm_state, @intFromBool(s.fullscreen), x.net_wm_state_fullscreen, 0);
            _ = x.send(Op.send_event, 0, &.{ x.root, mask }, &ev) catch {};
        }
        if (s.zoomed != xw.state.zoomed) {
            const ev = wmStateMessage(xw.xid, x.net_wm_state, @intFromBool(s.zoomed), x.net_wm_state_max_vert, x.net_wm_state_max_horz);
            _ = x.send(Op.send_event, 0, &.{ x.root, mask }, &ev) catch {};
        }
        if (s.topmost != xw.state.topmost) {
            const ev = wmStateMessage(xw.xid, x.net_wm_state, @intFromBool(s.topmost), x.net_wm_state_above, 0);
            _ = x.send(Op.send_event, 0, &.{ x.root, mask }, &ev) catch {};
        }
        xw.state = s;
    }

    fn vNowUs(_: *anyopaque) i64 {
        return nowUs();
    }

    fn nowUs() i64 {
        var ts: linux.timespec = undefined;
        _ = linux.clock_gettime(.MONOTONIC, &ts);
        return @as(i64, ts.sec) * 1_000_000 + @divFloor(@as(i64, ts.nsec), 1000);
    }

    fn timeMs() u32 {
        return @truncate(@as(u64, @intCast(@divFloor(nowUs(), 1000))));
    }

    // ---- Frames, the wait, and the poll ----

    fn vRequestFrame(_: *anyopaque, win: *Window) void {
        xwinOf(win).frame_wanted = true;
    }

    /// The time to the next frame of the windows, or null when no window wants one.
    fn frameLeftUs(x: *X11) ?i64 {
        for (x.wins.items) |xw| {
            if (xw.frame_wanted) break;
        } else return null;
        return @max(x.last_frame_us + frame_us - nowUs(), 0);
    }

    fn vWait(ptr: *anyopaque, timeout_us: ?i64) void {
        const x = self(ptr);
        if (x.events.items.len > 0 or x.queued.items.len > 0 or x.in.items.len >= 32) return;
        var limit = timeout_us;
        if (x.frameLeftUs()) |l| limit = if (limit) |t| @min(t, l) else l;
        if (x.drop_read) |r| {
            const l = @max(r.deadline_us - nowUs(), 0);
            limit = if (limit) |t| @min(t, l) else l;
        }
        if (x.a11y) |b| if (b.leftUs()) |l| {
            limit = if (limit) |t| @min(t, l) else l;
        };
        for (x.transfers.items) |tr| {
            const l = @max(tr.deadline_us - nowUs(), 0);
            limit = if (limit) |t| @min(t, l) else l;
        }
        if (x.drag_out) |*d| if (d.over) {
            // The pass that ended the drag has no event for the core. One
            // wait returns at once, so that `runDrag` sees the end.
            if (!d.woke) limit = 0;
            d.woke = true;
        } else if (!d.down) {
            const l = @max(d.deadline_us - nowUs(), 0);
            limit = if (limit) |t| @min(t, l) else l;
        };
        const ms: i32 = if (limit) |l| @intCast(@min(@divFloor(l +| 999, 1000), std.math.maxInt(i32))) else -1;
        // The connection, the wake of another thread, and the buses of the
        // screen readers: a wake or a message ends the wait, and bytes of
        // the server are read as before. `vPoll` reads the buses.
        var pfd = [5]linux.pollfd{
            .{ .fd = x.fd, .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = if (x.wake) |w| w.read_fd else -1, .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = if (x.a11y) |b| b.pollFd() else -1, .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = if (x.status_bus) |b| b.fd else -1, .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = if (x.tray_bus) |b| b.fd else -1, .events = linux.POLL.IN, .revents = 0 },
        };
        const r = linux.poll(&pfd, pfd.len, ms);
        if (@as(isize, @bitCast(r)) <= 0) return;
        if (pfd[1].revents != 0) x.wake.?.drain();
        if (pfd[0].revents != 0) _ = x.fill(32, 0) catch x.lost();
    }

    fn vWake(ptr: *anyopaque) void {
        if (self(ptr).wake) |w| w.signal();
    }

    /// The connection ended: each window gets a close request once.
    fn lost(x: *X11) void {
        if (x.closed) return;
        x.closed = true;
        for (x.wins.items) |xw| x.push(.{ .close = .{ .window = xw.win } });
    }

    /// Handles the events that the connection has, with no wait.
    fn drain(x: *X11) !void {
        x.handleQueued();
        while (try x.fill(32, 0)) {
            const e = try x.takeEvent();
            x.handle(&e);
            x.handleQueued();
        }
        if (x.drag_out != null) x.dragStep();
    }

    fn vPoll(ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void {
        const x = self(ptr);
        x.drain() catch x.lost();
        x.readReaders();
        x.readTray();
        if (x.drop_read) |r| if (nowUs() >= r.deadline_us) x.dropDone(false);
        x.dropTransfers(0);
        if (x.frameLeftUs()) |l| if (l == 0) {
            x.last_frame_us = nowUs();
            for (x.wins.items) |xw| if (xw.frame_wanted) {
                xw.frame_wanted = false;
                try x.events.append(x.gpa, .{ .frame = .{ .window = xw.win, .time_us = x.last_frame_us } });
            };
        };
        if (x.a11y) |b| b.sawEvents(x.events.items);
        try out.appendSlice(gpa, x.events.items);
        x.events.clearRetainingCapacity();
    }

    /// Handles the events of `queued` in their order, until none is left.
    /// A handler that reads a reply (`dndPosition`) adds the events before
    /// the reply to the list, so each event leaves the list first.
    fn handleQueued(x: *X11) void {
        while (x.queued.items.len > 0) {
            const e = x.queued.orderedRemove(0);
            x.handle(&e);
        }
    }

    fn mods(state: u16) Mods {
        return .{
            .shift = state & 1 != 0,
            .lock = state & 2 != 0,
            .control = state & 4 != 0,
            .mod1 = state & 8 != 0,
            .mod2 = state & 0x10 != 0,
            .mod4 = state & 0x40 != 0,
            .button1 = state & 0x100 != 0,
            .button2 = state & 0x200 != 0,
            .button3 = state & 0x400 != 0,
        };
    }

    fn handle(x: *X11, e: *const [32]u8) void {
        if (x.drag_out != null and x.dragEvent(e)) return;
        const code = e[0] & 0x7f;
        switch (code) {
            // KeyPress to LeaveNotify have the time at byte 4.
            2...8 => x.last_time = std.mem.readInt(u32, e[4..8], .little),
            28 => return x.propertyNotify(e),
            // DestroyNotify: the end of the owner of the XSETTINGS, or of
            // the source of a drag.
            17 => if (x.xsettings_owner != 0 and rd32(e, 8) == x.xsettings_owner) {
                x.xsettings_owner = 0;
                return x.settingsChanged();
            } else {
                // The source of a drag ended with no XdndLeave, or the
                // source of a drop before the end of its data.
                if (x.dnd_source != 0 and rd32(e, 8) == x.dnd_source) if (x.dnd_win) |dw| x.dndEnd(dw, true, false);
                if (x.drop_read) |r| if (r.source == rd32(e, 8)) x.dropDone(false);
                x.dropTransfers(rd32(e, 8));
                return;
            },
            // ClientMessage MANAGER on the root: a new owner of the XSETTINGS.
            33 => if (rd32(e, 4) == x.root and rd32(e, 8) == x.manager) {
                if (rd32(e, 16) == x.xsettings_sel) x.settingsChanged();
                return;
            },
            29 => return x.selectionClear(e),
            30 => return x.selectionRequest(e),
            31 => return x.dropNotify(e),
            generic => return x.fingerEvent(e),
            else => {},
        }
        const xw = x.winById(eventWindow(e) orelse return) orelse return;
        const win = xw.win;
        const rd16 = struct {
            fn f(b: *const [32]u8, at: usize) u16 {
                return std.mem.readInt(u16, b[at..][0..2], .little);
            }
        }.f;
        const ex = @as(f32, @floatFromInt(@as(i16, @bitCast(rd16(e, 24))))) / x.scale;
        const ey = @as(f32, @floatFromInt(@as(i16, @bitCast(rd16(e, 26))))) / x.scale;
        const state = rd16(e, 28);
        switch (code) {
            // KeyPress, KeyRelease.
            2, 3 => {
                const key = e[1];
                const pressed = code == 2;
                // A release with a press of the same key and time next is an autorepeat.
                if (!pressed and x.nextIsRepeat(e)) return;
                const repeat = pressed and x.held[key];
                x.held[key] = pressed;
                const sym = x.keysym(key, state);
                const m = mods(state);
                var ev: Event = .{ .key = .{ .window = win, .keysym = sym, .keycode = key, .pressed = pressed, .repeat = repeat, .mods = m, .time_ms = timeMs() } };
                if (pressed) {
                    var buf: [8]u8 = undefined;
                    const t = xkb.text(sym, m.control, m.mod1, &buf);
                    @memcpy(ev.key.text[0..t.len], t);
                    ev.key.text_len = @intCast(t.len);
                }
                x.push(ev);
            },
            // ButtonPress, ButtonRelease.
            4, 5 => {
                const b = e[1];
                const pressed = code == 4;
                if (b >= 4 and b <= 7) {
                    if (!pressed) return;
                    const dx: f32 = if (b == 6) -1 else if (b == 7) 1 else 0;
                    const dy: f32 = if (b == 4) -1 else if (b == 5) 1 else 0;
                    x.push(.{ .scroll = .{ .window = win, .dx = dx, .dy = dy, .x = ex, .y = ey, .mods = mods(state), .time_ms = timeMs() } });
                    return;
                }
                const button: u8 = switch (b) {
                    1 => 1,
                    2 => 2,
                    3 => 3,
                    else => return,
                };
                x.push(.{ .button = .{ .window = win, .button = button, .pressed = pressed, .x = ex, .y = ey, .mods = mods(state), .time_ms = timeMs() } });
            },
            // MotionNotify, EnterNotify.
            6, 7 => {
                x.px = ex;
                x.py = ey;
                win.feedPointer(ex, ey);
                x.push(.{ .motion = .{ .window = win, .x = ex, .y = ey, .mods = mods(state), .time_ms = timeMs() } });
            },
            // LeaveNotify.
            8 => x.push(.{ .leave = .{ .window = win } }),
            // FocusIn, FocusOut.
            9, 10 => {
                x.push(.{ .focus = .{ .window = win, .focused = code == 9, .grab = grabFocus(e) } });
                if (!grabFocus(e)) x.keyWindow(win, code == 9);
            },
            // Expose: the last frame again, once for the last of a series.
            12 => if (rd16(e, 16) == 0) x.putFrame(xw),
            // ConfigureNotify.
            22 => {
                xw.place = null;
                const size: geom.Size = .{ .w = x.logical(rd16(e, 20)), .h = x.logical(rd16(e, 22)) };
                if (size.w != win.size.w or size.h != win.size.h) {
                    win.size = size;
                    x.push(.{ .resize = .{ .window = win, .size = size } });
                }
            },
            // ClientMessage: WM_DELETE_WINDOW of WM_PROTOCOLS, or XDND.
            33 => {
                const typ = std.mem.readInt(u32, e[8..12], .little);
                if (e[1] == 32 and x.dndMessage(xw, typ, e)) return;
                const data = std.mem.readInt(u32, e[12..16], .little);
                if (typ == x.wm_protocols and data == x.wm_delete) x.push(.{ .close = .{ .window = win } });
            },
            else => {},
        }
    }

    pub fn push(x: *X11, ev: Event) void {
        x.events.append(x.gpa, ev) catch {};
    }

    /// The event after a key release: a press of the same key at the same time.
    fn nextIsRepeat(x: *X11, rel: *const [32]u8) bool {
        if (x.in.items.len < 32) _ = x.fill(32, 0) catch return false;
        if (x.in.items.len < 32) return false;
        const n = x.in.items[0..32];
        return n[0] & 0x7f == 2 and n[1] == rel[1] and std.mem.eql(u8, n[4..8], rel[4..8]);
    }

    // ---- Screen readers ----

    /// The time that the start of the app waits for the session bus.
    const status_wait_ms = 500;

    /// The hook of the core for the accessible nodes. The bridge starts
    /// when a screen reader asks for accessibility, at once or later.
    fn vSetAccessTree(ptr: *anyopaque, hook: plat.AccessTree) void {
        const x = self(ptr);
        const first = x.access_hook == null;
        x.access_hook = hook;
        if (!first) return;
        const addr = x.opts.bus_address orelse return;
        const bus = dbus.Conn.connectWith(x.gpa, addr, .{ .deadline_us = nowUs() + status_wait_ms * 1000 }) catch return;
        x.status_bus = bus;
        // First the rule and then the question, so no change is lost.
        bus.addMatch(atspi.status_rule) catch {};
        bus.deadline_us = nowUs() + status_wait_ms * 1000;
        const on = x.opts.accessibility or atspi.enabled(x.gpa, bus);
        bus.deadline_us = null;
        if (on) x.startReaders();
    }

    fn vAccessFocus(ptr: *anyopaque, win: *Window, id: u64) void {
        if (self(ptr).a11y) |b| b.focus(win, id);
    }

    fn vAccessChanged(ptr: *anyopaque, win: *Window) void {
        if (self(ptr).a11y) |b| b.changed(win);
    }

    fn vAnnounce(ptr: *anyopaque, win: *Window, text: []const u8, politeness: plat.Politeness) void {
        if (self(ptr).a11y) |b| b.announce(win, text, politeness);
    }

    /// Starts the bridge. The session bus has no other use then.
    fn startReaders(x: *X11) void {
        const bus = x.status_bus orelse return;
        const hook = x.access_hook orelse return;
        defer {
            bus.deinit();
            x.status_bus = null;
        }
        const addr = atspi.busAddress(x.gpa, bus) orelse return;
        defer x.gpa.free(addr);
        x.a11y = atspi.Bridge.start(x.gpa, addr, hook, .{ .ctx = x, .list = a11yWindows, .title = a11yTitle, .active = a11yActive }) catch |e| {
            std.debug.print("ztk: the accessibility bus failed: {s}\n", .{@errorName(e)});
            return;
        };
    }

    /// Answers the reader, tells it of the windows that came or went, and
    /// without a reader looks for the signal of one.
    fn readReaders(x: *X11) void {
        if (x.a11y) |b| {
            if (b.pollFd() >= 0 and (b.conn.readable(0) catch false)) b.onReadable();
            return b.update();
        }
        const bus = x.status_bus orelse return;
        while (true) {
            const m = if (bus.pending.items.len > 0) bus.pending.orderedRemove(0) else m: {
                if (!(bus.readable(0) catch false)) return;
                break :m bus.read(100) catch |e| {
                    if (e == error.Timeout) return;
                    bus.deinit();
                    x.status_bus = null;
                    return;
                };
            };
            if (m.type != .signal) {
                bus.other(m);
                continue;
            }
            defer m.deinit(x.gpa);
            if (std.mem.eql(u8, m.member, "PropertiesChanged") and atspi.statusOn(m.body)) return x.startReaders();
        }
    }

    // ---- Tray icons ----

    /// The panel of the desktop shows the icon through the session bus, as
    /// on Wayland. Gives 0 with no session bus.
    fn vTrayCreate(ptr: *anyopaque, _: *Window, icon: plat.TrayIcon, _: bool, tooltip: []const u8) plat.TrayId {
        const x = self(ptr);
        if (x.tray_bus == null) {
            const addr = x.opts.bus_address orelse return 0;
            const bus = dbus.Conn.connectWith(x.gpa, addr, .{ .deadline_us = nowUs() + status_wait_ms * 1000 }) catch return 0;
            x.tray_bus = bus;
            if (x.tray == null) x.tray = .{ .gpa = x.gpa, .app_id = x.opts.app_id };
            bus.objects = .{ .ctx = &x.tray.?, .call = sni.Tray.handle };
            bus.addMatch(sni.watcher_rule) catch {};
        }
        return x.tray.?.create(x.tray_bus.?, linux.getpid(), icon, tooltip);
    }

    fn vTraySet(ptr: *anyopaque, id: plat.TrayId, icon: plat.TrayIcon, _: bool, tooltip: []const u8, menu: plat.MenuId) void {
        const x = self(ptr);
        if (x.tray_bus) |bus| x.tray.?.set(bus, id, icon, tooltip, menu);
    }

    fn vTrayDrop(ptr: *anyopaque, id: plat.TrayId) void {
        const x = self(ptr);
        if (x.tray_bus) |bus| x.tray.?.drop(bus, id);
    }

    // The native menus of the trays only (`tray_menus`).

    fn vMenuSet(ptr: *anyopaque, m: *const plat.Menu) void {
        const x = self(ptr);
        if (x.tray_bus) |bus| x.tray.?.menuSet(bus, m);
    }

    fn vMenuEntrySet(ptr: *anyopaque, id: plat.MenuId, index: u32, e: *const plat.MenuEntry) void {
        const x = self(ptr);
        if (x.tray_bus) |bus| x.tray.?.menuEntrySet(bus, id, index, e);
    }

    fn vMenuDrop(ptr: *anyopaque, id: plat.MenuId) void {
        const x = self(ptr);
        if (x.tray_bus) |bus| x.tray.?.menuDrop(bus, id);
    }

    /// Answers the calls of the panel, and gives its actions as events.
    fn readTray(x: *X11) void {
        const bus = x.tray_bus orelse return;
        while (bus.readable(0) catch false) {
            const m = bus.read(100) catch |e| {
                if (e == error.Timeout) break;
                bus.deinit();
                x.tray_bus = null;
                return;
            };
            bus.other(m);
        }
        x.tray.?.give(bus, if (x.wins.items.len > 0) x.wins.items[0].win else null, x);
    }

    /// The window `win` got or lost the keyboard.
    fn keyWindow(x: *X11, win: *Window, on: bool) void {
        if (on) x.key_win = win else if (x.key_win == win) x.key_win = null;
        if (x.a11y) |b| b.activate(win, on);
    }

    fn a11yTitle(_: *anyopaque, win: *Window) []const u8 {
        return xwinOf(win).title.text();
    }

    fn a11yActive(ctx: *anyopaque) ?*Window {
        return self(ctx).key_win;
    }

    fn a11yWindows(ctx: *anyopaque, out: *std.ArrayListUnmanaged(*Window), gpa: std.mem.Allocator) void {
        for (self(ctx).wins.items) |xw| out.append(gpa, xw.win) catch {};
    }

    // ---- The clipboard ----

    fn rd32(e: *const [32]u8, at: usize) u32 {
        return std.mem.readInt(u32, e[at..][0..4], .little);
    }

    /// Sets this client as the owner of `CLIPBOARD`, with a copy of the text.
    fn vClipboardSet(ptr: *anyopaque, typ: []const u8, data: []const u8) void {
        const x = self(ptr);
        if (!std.mem.eql(u8, typ, "STRING")) return;
        const copy = x.gpa.dupe(u8, data) catch return;
        if (x.sel_text) |t| x.gpa.free(t);
        x.sel_text = copy;
        _ = x.send(Op.set_selection_owner, 0, &.{ x.sel_win, x.clipboard, x.last_time }, "") catch {};
    }

    /// The selection lost to another client.
    fn selectionClear(x: *X11, e: *const [32]u8) void {
        if (rd32(e, 8) != x.sel_win or rd32(e, 12) != x.clipboard) return;
        if (x.sel_text) |t| x.gpa.free(t);
        x.sel_text = null;
    }

    /// Answers a request for the selection: the list of the targets, the
    /// text in one property, or the start of an `INCR` transfer.
    fn selectionRequest(x: *X11, e: *const [32]u8) void {
        const time = rd32(e, 4);
        const requestor = rd32(e, 12);
        const selection = rd32(e, 16);
        const target = rd32(e, 20);
        // A property of None comes from an old client: use the target.
        var prop = rd32(e, 24);
        if (prop == 0) prop = target;
        const ok = x.answer(requestor, selection, target, prop) catch false;
        const ev = selectionNotify(time, requestor, selection, target, if (ok) prop else 0);
        // SendEvent with propagate false and an event mask of 0.
        _ = x.send(Op.send_event, 0, &.{ requestor, 0 }, &ev) catch {};
    }

    fn answer(x: *X11, requestor: u32, selection: u32, target: u32, prop: u32) !bool {
        if (selection == x.dnd.selection) return x.answerDrag(requestor, target, prop);
        const text = x.sel_text orelse return false;
        if (selection != x.clipboard) return false;
        if (target == x.targets) {
            const list = [_]u32{ x.targets, x.utf8_string, atom_string, x.text_atom };
            try x.propertyOn(requestor, prop, atom_atom, 32, 0, std.mem.sliceAsBytes(&list));
            return true;
        }
        const typ = if (target == x.utf8_string or target == x.text_atom) x.utf8_string else if (target == atom_string) atom_string else return false;
        try x.giveData(requestor, prop, typ, text, false);
        return true;
    }

    /// Answers a request for `XdndSelection`, the data of the drag out of
    /// a window.
    fn answerDrag(x: *X11, requestor: u32, target: u32, prop: u32) !bool {
        const o = x.drag_out orelse return false;
        var types = x.dragTypes();
        if (target == x.targets) {
            const list = [_]u32{ x.targets, types[0], types[1], types[2] };
            const n = 1 + (std.mem.indexOfScalar(u32, &types, 0) orelse types.len);
            try x.propertyOn(requestor, prop, atom_atom, 32, 0, std.mem.sliceAsBytes(list[0..n]));
            return true;
        }
        if (target == 0 or std.mem.indexOfScalar(u32, &types, target) == null) return false;
        try x.giveData(requestor, prop, target, if (target == x.dnd.uri_list) o.uris else o.text, true);
        x.dragProgress();
        return true;
    }

    /// Asks for the PropertyNotify and the DestroyNotify of a window of
    /// another client. This client has one event mask for each window, so
    /// each use sets both. The root and the windows of ztk have their own
    /// mask, with both events in it.
    fn watch(x: *X11, w: u32) void {
        if (w == 0 or w == x.root or w == x.sel_win or x.winById(w) != null) return;
        _ = x.send(Op.change_window_attributes, 0, &.{ w, 0x800, property_change | structure_notify }, "") catch {};
    }

    /// Ends the transfers to a window that is gone, and with `win` 0 the
    /// ones whose requestor stopped.
    fn dropTransfers(x: *X11, win: u32) void {
        const now = nowUs();
        var i: usize = 0;
        while (i < x.transfers.items.len) {
            const tr = x.transfers.items[i];
            if (if (win == 0) now >= tr.deadline_us else tr.requestor == win) {
                x.gpa.free(tr.data);
                _ = x.transfers.swapRemove(i);
            } else i += 1;
        }
    }

    /// Puts `text` into a property of the requestor of a selection, or
    /// starts an `INCR` transfer.
    fn giveData(x: *X11, requestor: u32, prop: u32, typ: u32, text: []const u8, drag: bool) !void {
        // The request has 6 words before the data.
        if (text.len <= (@as(usize, x.max_request) - 6) * 4) {
            try x.propertyOn(requestor, prop, typ, 8, 0, text);
            return;
        }
        // INCR: the property has the size, and the parts follow the deletes.
        const copy = try x.gpa.dupe(u8, text);
        errdefer x.gpa.free(copy);
        try x.transfers.append(x.gpa, .{ .requestor = requestor, .property = prop, .typ = typ, .data = copy, .drag = drag, .deadline_us = nowUs() + transfer_wait_us });
        x.watch(requestor);
        const size: u32 = @intCast(@min(text.len, std.math.maxInt(u32)));
        try x.propertyOn(requestor, prop, x.incr, 32, 0, std.mem.asBytes(&size));
    }

    /// ChangeProperty on any window, with the mode 0 (Replace) or 2 (Append).
    fn propertyOn(x: *X11, win: u32, prop: u32, typ: u32, format: u8, mode: u8, data: []const u8) !void {
        const units: u32 = @intCast(data.len / (format / 8));
        _ = try x.send(Op.change_property, mode, &.{ win, prop, typ, format, units }, data);
    }

    /// The delete of a property of an `INCR` transfer: the next part, and
    /// the end after the empty part.
    fn propertyNotify(x: *X11, e: *const [32]u8) void {
        const win = rd32(e, 4);
        const prop = rd32(e, 8);
        // A window manager can give the size of its frame after it shows the
        // window, with no move.
        if (prop == x.net_frame_extents and prop != 0) {
            if (x.winById(win)) |xw| xw.place = null;
            return;
        }
        // A new value or the delete of a source of the font settings.
        if ((win == x.root and prop == 23) or (win != 0 and win == x.xsettings_owner and prop == x.xsettings_prop)) return x.settingsChanged();
        // The next part of the data of a drop: the state 0 is NewValue.
        if (x.drop_read) |r| if (r.incr and win == r.xw.xid and prop == x.sel_prop and e[16] == 0) return x.dropPart();
        // The state 1 is Deleted.
        if (e[16] != 1) return;
        for (x.transfers.items, 0..) |*tr, i| if (tr.requestor == win and tr.property == prop) {
            tr.deadline_us = nowUs() + transfer_wait_us;
            if (tr.drag) x.dragProgress();
            const n = nextPart(tr.data.len, tr.sent);
            x.propertyOn(win, prop, tr.typ, 8, 0, tr.data[tr.sent..][0..n]) catch {};
            tr.sent += n;
            if (n == 0) {
                x.gpa.free(tr.data);
                _ = x.transfers.swapRemove(i);
            }
            return;
        };
    }

    /// Reads the text of `CLIPBOARD` from its owner. Null when this client
    /// owns it, as the core has the data, or when no owner answers.
    fn vClipboardGet(ptr: *anyopaque, gpa: std.mem.Allocator, typ: []const u8) ?[]u8 {
        const x = self(ptr);
        if (!std.mem.eql(u8, typ, "STRING") or x.sel_text != null) return null;
        for ([_]u32{ x.utf8_string, atom_string }) |target| {
            if (x.convert(gpa, target) catch null) |data| return data;
        }
        return null;
    }

    fn convert(x: *X11, gpa: std.mem.Allocator, target: u32) !?[]u8 {
        // The property `sel_prop` of `sel_win` gets the data.
        _ = try x.send(Op.delete_property, 0, &.{ x.sel_win, x.sel_prop }, "");
        _ = try x.send(Op.convert_selection, 0, &.{ x.sel_win, x.clipboard, target, x.sel_prop, x.last_time }, "");
        const ev = (try x.waitEvent(31, 8, x.sel_win)) orelse return null;
        if (rd32(&ev, 20) == 0) return null;
        var out: std.ArrayListUnmanaged(u8) = .empty;
        errdefer out.deinit(gpa);
        const first = try x.getProperty(x.sel_win, gpa, &out);
        if (first == x.incr) {
            // The delete of the INCR property in getProperty asks for the
            // first part. Each part comes as a new value of the property.
            out.clearRetainingCapacity();
            while (true) {
                if (!try x.waitProperty()) return null;
                const before = out.items.len;
                _ = try x.getProperty(x.sel_win, gpa, &out);
                if (out.items.len == before) break;
                if (out.items.len > max_clipboard) return null;
            }
        }
        return try out.toOwnedSlice(gpa);
    }

    /// GetProperty of `sel_prop` of the window `win` with delete, appended
    /// to `out`. Gives the type, or 0 when the window has no such property.
    fn getProperty(x: *X11, win: u32, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(u8)) !u32 {
        const words: u32 = @intCast(max_clipboard / 4);
        const seq = try x.send(Op.get_property, 1, &.{ win, x.sel_prop, 0, 0, words }, "");
        const r = try x.reply(seq);
        defer x.gpa.free(r);
        const format = r[1];
        const typ = std.mem.readInt(u32, r[8..12], .little);
        // The bytes that did not fit: a cut value is no value.
        if (std.mem.readInt(u32, r[12..16], .little) != 0) return error.TooLarge;
        const units = std.mem.readInt(u32, r[16..20], .little);
        const n = @as(usize, units) * (format / 8);
        if (32 + n > r.len) return error.BadReply;
        try out.appendSlice(gpa, r[32..][0..n]);
        return typ;
    }

    /// Waits for a PropertyNotify of `sel_prop` with the state NewValue (0).
    fn waitProperty(x: *X11) !bool {
        while (try x.waitEvent(28, 4, x.sel_win)) |e| {
            if (rd32(&e, 8) == x.sel_prop and e[16] == 0) return true;
        }
        return false;
    }

    /// Reads until an event of `code` with the window `win` at byte `at`,
    /// and keeps the other events for the poll. Null after a second with
    /// no such event.
    fn waitEvent(x: *X11, code: u8, at: usize, win: u32) !?[32]u8 {
        const end = nowUs() + @as(i64, selection_wait_ms) * 1000;
        while (true) {
            const left = end - nowUs();
            if (left <= 0) return null;
            if (!try x.fill(32, @intCast(@divFloor(left + 999, 1000)))) return null;
            const kind = x.in.items[0];
            if (kind == 1) {
                // A reply to no wait of this client: skip it.
                const n = 32 + @as(usize, std.mem.readInt(u32, x.in.items[4..8], .little)) * 4;
                if (!try x.fill(n, 5000)) return error.Timeout;
                x.consume(n);
                continue;
            }
            const e = try x.takeEvent();
            if (kind == 0) continue;
            if (e[0] & 0x7f == code and rd32(&e, at) == win) return e;
            try x.queued.append(x.gpa, e);
        }
    }

    // ---- Drops from other apps (XDND) ----

    fn vDropTypes(ptr: *anyopaque, win: *Window, types: plat.DropTypes) void {
        const x = self(ptr);
        const xw = xwinOf(win);
        xw.drop_types = types;
        if (types.any()) {
            x.property(xw.xid, x.dnd.aware, atom_atom, 32, std.mem.asBytes(&xdnd.version)) catch {};
        } else {
            _ = x.send(Op.delete_property, 0, &.{ xw.xid, x.dnd.aware }, "") catch {};
        }
    }

    fn vSetDropTest(ptr: *anyopaque, hook: plat.DropTest) void {
        self(ptr).drop_test = hook;
    }

    /// Handles a ClientMessage of XDND. False for another type.
    fn dndMessage(x: *X11, xw: *XWin, typ: u32, e: *const [32]u8) bool {
        const d = x.dnd;
        if (typ == d.enter) {
            x.dndEnter(xw, e);
        } else if (typ == d.position) {
            x.dndPosition(xw, e);
        } else if (typ == d.leave) {
            if (xdnd.word(e, 0) == x.dnd_source) x.dndEnd(x.dnd_win orelse xw, true, false);
        } else if (typ == d.drop) {
            x.dndDrop(xw, e);
        } else return false;
        return true;
    }

    fn dndEnter(x: *X11, xw: *XWin, e: *const [32]u8) void {
        if (x.dnd_source != 0) x.dndEnd(x.dnd_win orelse xw, true, false);
        const en = xdnd.parseEnter(e);
        if (en.version < xdnd.min_version or !xw.drop_types.any()) return;
        x.dnd_source = en.source;
        x.dnd_win = xw;
        x.dnd_inside = false;
        x.dnd_choice = null;
        // The DestroyNotify of the source ends the drag.
        x.watch(en.source);
        x.dnd_offer = .of(x.dnd, &en.types);
        if (!en.more) return;
        // More than 3 types: the list XdndTypeList of the source.
        const seq = x.send(Op.get_property, 0, &.{ en.source, x.dnd.type_list, atom_atom, 0, 256 }, "") catch return;
        const r = x.reply(seq) catch return;
        defer x.gpa.free(r);
        if (r[1] != 32) return;
        const n = @min(std.mem.readInt(u32, r[16..20], .little), (r.len - 32) / 4);
        const list = x.gpa.alloc(u32, n) catch return;
        defer x.gpa.free(list);
        for (list, 0..) |*t, i| t.* = std.mem.readInt(u32, r[32 + 4 * i ..][0..4], .little);
        x.dnd_offer = .of(x.dnd, list);
    }

    fn dndPosition(x: *X11, xw: *XWin, e: *const [32]u8) void {
        const source = xdnd.word(e, 0);
        if (source != x.dnd_source or x.dnd_win != xw) return;
        const rp = xdnd.rootPoint(e);
        const offer = x.dnd_offer.kinds();
        x.dnd_want = .{};
        if (x.translate(xw.xid, rp.x, rp.y)) |at| {
            x.dnd_at = .{ @as(f32, @floatFromInt(at.x)) / x.scale, @as(f32, @floatFromInt(at.y)) / x.scale };
            x.dnd_want = if (x.drop_test) |t| t.call(t.ctx, xw.win, x.dnd_at[0], x.dnd_at[1], offer) else xw.drop_types;
        }
        x.dnd_choice = x.dnd_offer.pick(x.dnd_want);
        const ok = x.dnd_choice != null;
        // A move only for a drag of this app: another app deletes its data
        // after a move, and a drop script cannot say that it wants that.
        const move = source == x.sel_win and x.drag_out != null and xdnd.word(e, 4) == x.dnd.action_move;
        x.dnd_action = if (move) x.dnd.action_move else x.dnd.action_copy;
        const ev = xdnd.status(x.dnd, xw.xid, source, if (ok) x.dnd_action else 0);
        _ = x.send(Op.send_event, 0, &.{ source, 0 }, &ev) catch {};
        if (ok) {
            x.push(.{ .drop = .{
                .window = xw.win,
                .phase = if (x.dnd_inside) .over else .enter,
                .x = x.dnd_at[0],
                .y = x.dnd_at[1],
                .offers_files = offer.files,
                .offers_text = offer.text,
            } });
        } else if (x.dnd_inside) {
            x.push(.{ .drop = .{ .window = xw.win, .phase = .leave } });
        }
        x.dnd_inside = ok;
    }

    /// The point of the root window in the window `xid`, in device pixels,
    /// and the child of the window there, or 0.
    fn translate(x: *X11, xid: u32, rx: i16, ry: i16) ?struct { x: i16, y: i16, child: u32 } {
        const xy = @as(u32, @as(u16, @bitCast(rx))) | (@as(u32, @as(u16, @bitCast(ry))) << 16);
        const seq = x.send(Op.translate_coordinates, 0, &.{ x.root, xid, xy }, "") catch return null;
        const r = x.reply(seq) catch return null;
        defer x.gpa.free(r);
        return .{ .x = std.mem.readInt(i16, r[12..14], .little), .y = std.mem.readInt(i16, r[14..16], .little), .child = std.mem.readInt(u32, r[8..12], .little) };
    }

    /// A drop: ask for the data and return. The drop event comes with the
    /// data (`dropDone`). One read is open at a time.
    fn dndDrop(x: *X11, xw: *XWin, e: *const [32]u8) void {
        const source = xdnd.word(e, 0);
        if (source != x.dnd_source or x.dnd_win != xw) {
            // No drag of this source is open: the drop fails, and the
            // source gets its end.
            const ev = xdnd.finished(x.dnd, xw.xid, source, 0);
            _ = x.send(Op.send_event, 0, &.{ source, 0 }, &ev) catch {};
            return;
        }
        const choice = x.dnd_choice orelse return x.dndEnd(xw, true, true);
        // The data of a drop event that the core does not have yet stays.
        const busy = x.drop_read != null or for (x.events.items) |ev| {
            if (ev == .drop and ev.drop.phase == .drop) break true;
        } else false;
        if (busy) return x.dndEnd(xw, true, true);
        _ = x.send(Op.delete_property, 0, &.{ xw.xid, x.sel_prop }, "") catch {};
        _ = x.send(Op.convert_selection, 0, &.{ xw.xid, x.dnd.selection, choice.target, x.sel_prop, xdnd.word(e, 2) }, "") catch {};
        x.drop_read = .{ .xw = xw, .source = source, .choice = choice, .want = x.dnd_want, .at = x.dnd_at, .action = x.dnd_action, .deadline_us = nowUs() + drop_wait_us };
        x.dndEnd(xw, false, false);
    }

    /// SelectionNotify: the data is in the property, or the property is
    /// None when the source has no data of the type.
    fn dropNotify(x: *X11, e: *const [32]u8) void {
        const r = x.drop_read orelse return;
        if (rd32(e, 8) != r.xw.xid or rd32(e, 12) != x.dnd.selection or rd32(e, 16) != r.choice.target) return;
        if (rd32(e, 20) == 0) return x.dropDone(false);
        if (!r.incr) x.dropPart();
    }

    /// Reads the property with the data of a drop: all of it, the start of
    /// an `INCR` transfer, or its next part. An empty part is the end.
    fn dropPart(x: *X11) void {
        const r = &x.drop_read.?;
        const before = r.data.items.len;
        const typ = x.getProperty(r.xw.xid, x.gpa, &r.data) catch return x.dropDone(false);
        r.deadline_us = nowUs() + drop_wait_us;
        if (r.data.items.len > max_clipboard) return x.dropDone(false);
        if (!r.incr) {
            if (typ == 0) return x.dropDone(false);
            if (typ != x.incr) return x.dropDone(true);
            // The delete of the property asks for the first part.
            r.data.clearRetainingCapacity();
            r.incr = true;
        } else if (typ != 0 and r.data.items.len == before) x.dropDone(true);
    }

    /// The end of the read of a drop: the drop event, or `leave` when the
    /// source gave no data, and the `XdndFinished`.
    fn dropDone(x: *X11, got: bool) void {
        var r = x.drop_read orelse return;
        x.drop_read = null;
        defer r.data.deinit(x.gpa);
        var ok = false;
        if (got) if (dropData(x.gpa, r.choice.kind, r.data.items, r.want)) |d| {
            // The core can have the event of the last drop in its queue
            // while a nested poll reads this one, so its data stays for
            // one more drop.
            x.gpa.free(x.drop_prev);
            x.drop_prev = x.drop_data;
            x.drop_data = d.data;
            // The target can be gone since the drop, and a uri-list with
            // no file has no data for a target of files only.
            const offer: plat.DropTypes = .{ .files = d.files, .text = !d.files };
            const now = if (x.drop_test) |t| t.call(t.ctx, r.xw.win, r.at[0], r.at[1], offer) else r.want;
            ok = if (d.files) now.files and d.data.len > 0 else now.text;
            if (ok) x.push(.{ .drop = .{
                .window = r.xw.win,
                .phase = .drop,
                .x = r.at[0],
                .y = r.at[1],
                .files = if (d.files) d.data else "",
                .text = if (d.files) "" else d.data,
            } });
        } else |_| {};
        if (!ok) x.push(.{ .drop = .{ .window = r.xw.win, .phase = .leave } });
        const ev = xdnd.finished(x.dnd, r.xw.xid, r.source, if (ok) r.action else 0);
        _ = x.send(Op.send_event, 0, &.{ r.source, 0 }, &ev) catch {};
    }

    /// The end of a drag: a leave event when it fails after it came
    /// inside, and after a drop (`finish`), the `XdndFinished`.
    fn dndEnd(x: *X11, xw: *XWin, failed: bool, finish: bool) void {
        const source = x.dnd_source;
        if (x.dnd_inside and failed) x.push(.{ .drop = .{ .window = xw.win, .phase = .leave } });
        x.dnd_source = 0;
        x.dnd_win = null;
        x.dnd_offer = .{};
        x.dnd_choice = null;
        x.dnd_inside = false;
        if (source == 0 or !finish) return;
        const ev = xdnd.finished(x.dnd, xw.xid, source, if (failed) 0 else x.dnd_action);
        _ = x.send(Op.send_event, 0, &.{ source, 0 }, &ev) catch {};
    }

    // ---- Drags out of a window (XDND) ----

    /// The types of the data of the drag out of a window, 0 for none.
    fn dragTypes(x: *X11) [3]u32 {
        const o = x.drag_out orelse return .{ 0, 0, 0 };
        if (o.text.len == 0) return .{ x.dnd.uri_list, 0, 0 };
        if (o.uris.len == 0) return .{ x.dnd.text_utf8, x.dnd.utf8_string, 0 };
        return .{ x.dnd.uri_list, x.dnd.text_utf8, x.dnd.utf8_string };
    }

    /// Runs a drag of files or text to its end, with a grab of the pointer
    /// and the keyboard until the release. The drag needs a button that is
    /// down, so a script starts it from a binding of a button motion.
    fn vDragStart(ptr: *anyopaque, win: *Window, d: plat.DragData) plat.DragAction {
        return dragOut(self(ptr), xwinOf(win), d);
    }

    fn dragOut(x: *X11, xw: *XWin, d: plat.DragData) plat.DragAction {
        if (x.closed or x.drag_out != null) return .none;
        var uris: std.ArrayListUnmanaged(u8) = .empty;
        defer uris.deinit(x.gpa);
        for (d.files) |f| {
            portal.appendFileUri(x.gpa, &uris, f) catch return .none;
            uris.appendSlice(x.gpa, "\r\n") catch return .none;
        }
        // A script that runs during the drag can free the text.
        const text = x.gpa.dupe(u8, d.text) catch return .none;
        defer x.gpa.free(text);
        x.drag_out = .{ .uris = uris.items, .text = text, .xw = xw, .allow_move = d.allow_move };
        const action = x.runDrag(d.pump) catch |e| blk: {
            if (e == error.Disconnected) x.lost();
            break :blk .none;
        };
        x.drag_out = null;
        return action;
    }

    fn runDrag(x: *X11, pump: ?plat.DragPump) !plat.DragAction {
        const d = &x.drag_out.?;
        const types = x.dragTypes();
        const count = std.mem.indexOfScalar(u32, &types, 0) orelse types.len;
        try x.property(x.sel_win, x.dnd.type_list, atom_atom, 32, std.mem.sliceAsBytes(types[0..count]));
        const since = x.last_time;
        _ = try x.send(Op.set_selection_owner, 0, &.{ x.sel_win, x.dnd.selection, since }, "");
        if (x.selectionOwner(x.dnd.selection) != x.sel_win) return .none;
        // The time of the start: the server skips this when another client
        // became the owner after it.
        defer _ = x.send(Op.set_selection_owner, 0, &.{ 0, x.dnd.selection, since }, "") catch 0;
        // The grab gives each event relative to the window, asynchronous (1).
        const xid = d.xw.?.xid;
        d.cursor = x.cursorOf(.not_allowed);
        if (!try x.grabbed(try x.send(Op.grab_pointer, 0, &.{ xid, grab_mask | (1 << 16) | (1 << 24), 0, d.cursor, 0 }, ""))) return .none;
        defer if (d.down) x.endGrab();
        _ = try x.grabbed(try x.send(Op.grab_keyboard, 0, &.{ xid, 0, 1 | (1 << 8) }, ""));
        // With no button down, the release came before the grab.
        const q = try x.reply(try x.send(Op.query_pointer, 0, &.{x.root}, ""));
        defer x.gpa.free(q);
        const state = std.mem.readInt(u16, q[24..26], .little);
        if (state & 0x700 == 0) return .none;
        d.held = state & 0x700;
        d.button = @intCast(@ctz(d.held) - 7);
        d.src = .{ .atoms = x.dnd, .window = x.sel_win, .types = types };
        d.at = .{ .x = std.mem.readInt(i16, q[16..18], .little), .y = std.mem.readInt(i16, q[18..20], .little), .state = state };
        errdefer {
            d.src.cancel();
            x.sendDrag(&d.src);
        }
        while (!d.over and !x.closed) {
            if (pump) |p| {
                // The pass of the core calls `vWait` and `vPoll`.
                if (p.call(p.ctx)) continue;
                d.src.cancel();
                x.sendDrag(&d.src);
                break;
            }
            vWait(x, null);
            try x.drain();
        }
        return d.src.result;
    }

    /// Handles an event of the drag out of a window. False for an event
    /// that the core gets as usual.
    fn dragEvent(x: *X11, e: *const [32]u8) bool {
        const d = &x.drag_out.?;
        const code = e[0] & 0x7f;
        switch (code) {
            // The core gets no key and no other button until the release.
            // After Escape, the grab stays until then, so that the rest of
            // the motion starts no new drag.
            2, 3 => {
                // The core knows of a key from before the drag, so it gets
                // the release.
                if (!d.down or (code == 3 and x.held[e[1]])) return false;
                x.last_time = rd32(e, 4);
                if (code == 2 and x.keysym(e[1], 0) == 0xff1b) d.src.cancel();
            },
            4, 7, 8 => return d.down,
            5 => {
                if (!d.down) return false;
                // The core knows of a button from before the drag.
                if (e[1] != d.button) return e[1] > 3 or d.held & (@as(u16, 0x80) << @intCast(e[1])) == 0;
                x.last_time = rd32(e, 4);
                x.dragStep();
                d.down = false;
                x.endGrab();
                x.dragStep();
                // The core gets the release now, and not at the end, so it
                // has no held button while the target reads the data.
                return false;
            },
            6 => {
                if (!d.down) return false;
                x.last_time = rd32(e, 4);
                d.at = .{ .x = std.mem.readInt(i16, e[20..22], .little), .y = std.mem.readInt(i16, e[22..24], .little), .state = std.mem.readInt(u16, e[28..30], .little) };
            },
            9, 10 => return grabFocus(e),
            // UnmapNotify: the server ended the grab with no event, and the
            // release goes to another window.
            18 => {
                const xw = d.xw orelse return false;
                if (rd32(e, 8) != xw.xid or !d.down) return false;
                x.dragWindowGone(d);
                for (1..4) |b| if (d.held & (@as(u16, 0x80) << @intCast(b)) != 0) {
                    x.push(.{ .button = .{ .window = xw.win, .button = @intCast(b), .pressed = false, .x = x.px, .y = x.py, .mods = .{}, .time_ms = timeMs() } });
                };
                return false;
            },
            17 => {
                d.src.gone(rd32(e, 8));
                return false;
            },
            33 => {
                if (rd32(e, 4) != x.sel_win) return false;
                const typ = rd32(e, 8);
                const before = d.src.phase;
                if (typ == x.dnd.status) d.src.status(e);
                if (typ == x.dnd.finished) d.src.finished(e);
                if (d.src.phase == .dropped and before != .dropped) x.dragDropped();
            },
            else => return false,
        }
        return true;
    }

    /// The start of the wait for the end of the drop.
    fn dragDropped(x: *X11) void {
        const d = &x.drag_out.?;
        d.limit_us = nowUs() + finish_total_us;
        x.dragProgress();
    }

    /// The target took data of the drag: it gets more time, up to the limit.
    fn dragProgress(x: *X11) void {
        const d = if (x.drag_out) |*d| d else return;
        if (d.src.phase == .dropped) d.deadline_us = @min(nowUs() + finish_wait_us, d.limit_us);
    }

    /// The step of the drag after the events that the connection has: the
    /// search for the window under the last point, the drop after the
    /// release, and the end of the wait for an answer.
    fn dragStep(x: *X11) void {
        const d = &x.drag_out.?;
        if (d.over or d.button == 0) return;
        const was = x.quiet;
        x.quiet = true;
        defer x.quiet = was;
        const src = &d.src;
        if (d.at) |p| {
            // The search costs some requests, so only the last of the
            // motions that wait gets it.
            d.at = null;
            const target = if (src.phase == .drag) x.dragTarget(p.x, p.y) else null;
            // The DestroyNotify of the target ends the wait for its answers.
            if (target) |t| if (src.target == null or src.target.?.win != t.win) x.watch(t.win);
            src.motion(target, p.x, p.y, x.last_time, d.allow_move and p.state & 4 == 0);
        }
        if (d.down) {
            const cid = x.cursorOf(if (src.accepted) .grabbing else .not_allowed);
            if (cid != d.cursor) {
                d.cursor = cid;
                _ = x.send(Op.change_active_pointer_grab, 0, &.{ cid, 0, grab_mask }, "") catch {};
            }
        } else if (src.phase == .drag) {
            src.release(x.last_time);
            if (src.phase == .dropped) x.dragDropped() else d.deadline_us = nowUs() + status_wait_us;
        } else if (src.phase != .done and nowUs() >= d.deadline_us) src.cancel();
        x.sendDrag(src);
        if (!d.down and src.phase == .done) d.over = true;
    }

    /// The window of a drag goes away, or it is hidden. A drag with the button down ends.
    /// After the release `sel_win` has the data, so the drop goes on.
    fn dragWindowGone(x: *X11, d: *DragOut) void {
        d.xw = null;
        if (!d.down or d.button == 0) return;
        d.src.cancel();
        d.down = false;
        x.endGrab();
        x.dragStep();
    }

    fn sendDrag(x: *X11, src: *xdndsrc.Source) void {
        for (src.take()) |m| _ = x.send(Op.send_event, 0, &.{ m.dest, 0 }, &m.event) catch {};
    }

    /// True when the reply of a grab has the status Success (0).
    fn grabbed(x: *X11, seq: u16) !bool {
        const r = try x.reply(seq);
        defer x.gpa.free(r);
        return r[1] == 0;
    }

    /// A focus event of the mode NotifyGrab (1) or NotifyUngrab (2): the
    /// focus of the window stays.
    fn grabFocus(e: *const [32]u8) bool {
        const code = e[0] & 0x7f;
        return (code == 9 or code == 10) and (e[8] == 1 or e[8] == 2);
    }

    /// Ends the grabs of a drag, and removes their focus events.
    fn endGrab(x: *X11) void {
        _ = x.send(Op.ungrab_keyboard, 0, &.{0}, "") catch return;
        _ = x.send(Op.ungrab_pointer, 0, &.{0}, "") catch return;
        x.sync() catch return;
        var i: usize = 0;
        while (i < x.queued.items.len) {
            if (grabFocus(&x.queued.items[i])) _ = x.queued.orderedRemove(i) else i += 1;
        }
    }

    /// The window at a point of the root that takes drags: from the
    /// toplevel under the point down to the first one with `XdndAware`.
    /// The root window can have an `XdndProxy` of its own.
    fn dragTarget(x: *X11, rx: i16, ry: i16) ?xdndsrc.Target {
        var w = x.root;
        for (0..32) |_| {
            const at = x.translate(w, rx, ry) orelse return null;
            if (at.child == 0) break;
            w = at.child;
            if (x.dragAware(w)) |t| return t;
        }
        return x.dragAware(x.root);
    }

    fn dragAware(x: *X11, w: u32) ?xdndsrc.Target {
        var dest = w;
        // A proxy counts only when it names itself, as the specification
        // asks: the property of a client that ended can stay.
        const proxy = x.word32(w, x.dnd.proxy, atom_window);
        if (proxy != 0 and x.word32(proxy, x.dnd.proxy, atom_window) == proxy) dest = proxy;
        const ver = x.word32(dest, x.dnd.aware, atom_atom);
        if (ver < xdnd.min_version) return null;
        return .{ .win = w, .dest = dest, .version = @intCast(@min(ver, xdnd.version)) };
    }

    /// The first word of a property of format 32, or 0.
    fn word32(x: *X11, w: u32, prop: u32, typ: u32) u32 {
        const seq = x.send(Op.get_property, 0, &.{ w, prop, typ, 0, 1 }, "") catch return 0;
        const r = x.reply(seq) catch return 0;
        defer x.gpa.free(r);
        if (r[1] != 32 or r.len < 36) return 0;
        return std.mem.readInt(u32, r[32..36], .little);
    }

    // ---- The draw ----

    fn vTarget(ptr: *anyopaque, win: *Window) Target {
        _ = ptr;
        return .{ .ctx = xwinOf(win), .draw = drawFrame, .maps = true };
    }

    fn drawFrame(ctx: *anyopaque, frame: *const Frame) anyerror!void {
        const xw: *XWin = @ptrCast(@alignCast(ctx));
        const x = xw.owner;
        if (x.closed) return;
        for (frame.patches.items) |p| try xw.atlas.applyPatch(p);
        const scene = &frame.scene;
        const need = @as(usize, scene.width) * scene.height * 4;
        const drawn = try xw.back.draw(x.gpa, scene, &xw.atlas, frame.patches.items);
        if (drawn.damage.n == 0 and xw.shown_w == scene.width and xw.shown_h == scene.height) return;
        if (xw.spare.items.len != need) {
            try xw.spare.resize(x.gpa, need);
            xw.spare_seq = 0;
        }
        // The bytes B, G, R, X of a little-endian TrueColor visual: only
        // the pixels that the spare lacks.
        _ = xw.back.copy(xw.spare.items, &xw.spare_seq, false);
        // The old image of `shown` is the next spare.
        x.lock.lock();
        std.mem.swap(std.ArrayListUnmanaged(u8), &xw.spare, &xw.shown_buf);
        std.mem.swap(u64, &xw.spare_seq, &xw.shown_seq);
        xw.shown = xw.shown_buf.items;
        const same = xw.shown_w == scene.width and xw.shown_h == scene.height;
        xw.shown_w = scene.width;
        xw.shown_h = scene.height;
        x.lock.unlock();
        // Only the rows of the damage go to the server.
        var rows: [2]u32 = .{ scene.height, 0 };
        for (drawn.damage.items()) |d| {
            rows[0] = @min(rows[0], @as(u32, @intCast(@max(d[1], 0))));
            rows[1] = @max(rows[1], @as(u32, @intCast(@max(d[3], 0))));
        }
        x.putRows(xw, if (same) rows else .{ 0, scene.height });
    }

    /// Sends the last frame with PutImage: all of it, for an expose.
    fn putFrame(x: *X11, xw: *XWin) void {
        x.putRows(xw, .{ 0, std.math.maxInt(u32) });
    }

    /// Sends the rows ROWS (first, end) of the last frame with PutImage
    /// (format ZPixmap, 2), in parts that fit the largest request.
    fn putRows(x: *X11, xw: *XWin, rows: [2]u32) void {
        x.lock.lock();
        const w = xw.shown_w;
        const h: usize = @min(xw.shown_h, rows[1]);
        const data = xw.shown;
        x.lock.unlock();
        if (w == 0 or h == 0) return;
        const row = @as(usize, w) * 4;
        const rows_per = @max(1, (@as(usize, x.max_request) * 4 - 24) / row);
        var y: usize = rows[0];
        while (y < h) {
            const n = @min(rows_per, h - y);
            _ = x.send(Op.put_image, 2, &.{
                xw.xid,
                xw.gc,
                w | (@as(u32, @intCast(n)) << 16),
                @as(u32, @intCast(y)) << 16,
                @as(u32, x.root_depth) << 8,
            }, data[y * row .. (y + n) * row]) catch return;
            y += n;
        }
    }

    // ---- Cursors ----

    const Render = struct { opcode: u8, argb32: u32 };

    fn vSetCursor(ptr: *anyopaque, w: *Window, shape: plat.Cursor) void {
        const x = self(ptr);
        const cid = x.cursorOf(shape);
        if (cid == 0) return;
        _ = x.send(Op.change_window_attributes, 0, &.{ xwinOf(w).xid, 0x4000, cid }, "") catch {};
    }

    /// The glyph of the cursor font for a shape. Its mask is the next glyph.
    fn glyphOf(shape: plat.Cursor) u16 {
        return switch (shape) {
            .default, .none => 68, // left_ptr
            .pointer => 60, // hand2
            .text => 152, // xterm
            .wait, .progress => 150, // watch
            .crosshair => 34, // crosshair
            .move => 52, // fleur
            .not_allowed => 24, // circle
            .help => 92, // question_arrow
            .grab => 58, // hand1, when the server has no RENDER
            .grabbing => 52, // fleur, when the server has no RENDER
            .ew_resize => 108, // sb_h_double_arrow
            .ns_resize => 116, // sb_v_double_arrow
            .nwse_resize => 14, // bottom_right_corner
            .nesw_resize => 12, // bottom_left_corner
        };
    }

    /// The cursor of a shape, made at its first use, or 0 when the server
    /// refuses it.
    fn cursorOf(x: *X11, shape: plat.Cursor) u32 {
        const i = @backingInt(shape);
        if (x.cursors[i] != 0) return x.cursors[i];
        if (shape == .none) {
            x.cursors[i] = x.blankCursor() catch 0;
            return x.cursors[i];
        }
        if (x.themeCursor(shape)) |c| {
            x.cursors[i] = c;
            return c;
        } else |_| {}
        const hand: ?art.Hand = switch (shape) {
            .grab => .grab,
            .grabbing => .grabbing,
            else => null,
        };
        if (hand) |h| {
            if (x.handCursor(h)) |c| {
                x.cursors[i] = c;
                return c;
            } else |_| {}
        }
        x.cursors[i] = x.glyphCursor(glyphOf(shape)) catch 0;
        return x.cursors[i];
    }

    /// The cursor `none`: a cursor of one pixel with a mask of 0, so the
    /// pointer shows nothing. The pixmap of depth 1 is cleared with a fill,
    /// since a new pixmap has no defined content.
    fn blankCursor(x: *X11) !u32 {
        const pix = x.newId();
        _ = try x.send(Op.create_pixmap, 1, &.{ pix, x.root, 1 | (1 << 16) }, "");
        defer _ = x.send(Op.free_pixmap, 0, &.{pix}, "") catch {};
        const gc = x.newId();
        // GCForeground (bit 2) of 0.
        _ = try x.send(Op.create_gc, 0, &.{ gc, pix, 1 << 2, 0 }, "");
        _ = try x.send(Op.poly_fill_rectangle, 0, &.{ pix, gc, 0, 1 | (1 << 16) }, "");
        _ = x.send(Op.free_gc, 0, &.{gc}, "") catch {};
        const cid = x.newId();
        // The source and the mask are the pixmap; the colors and the hot spot are 0.
        _ = try x.send(Op.create_cursor, 0, &.{ cid, pix, pix, 0, 0, 0, 0 }, "");
        return cid;
    }

    fn glyphCursor(x: *X11, glyph: u16) !u32 {
        if (x.cursor_font == 0) {
            const fid = x.newId();
            _ = try x.send(Op.open_font, 0, &.{ fid, 6 }, "cursor");
            x.cursor_font = fid;
        }
        const cid = x.newId();
        // Black on white: the red, green, and blue of the fore and of the back color.
        _ = try x.send(Op.create_glyph_cursor, 0, &.{ cid, x.cursor_font, x.cursor_font, @as(u32, glyph) | (@as(u32, glyph + 1) << 16), 0, 0xffff << 16, 0xffffffff }, "");
        return cid;
    }

    /// Waits for the answer to a request with no effect, so each error of
    /// the requests before it is read and counted.
    fn sync(x: *X11) !void {
        const seq = try x.send(Op.get_input_focus, 0, &.{}, "");
        x.gpa.free(try x.reply(seq));
    }

    /// The major opcode of RENDER and its picture format ARGB32.
    fn renderInfo(x: *X11) !Render {
        if (x.render) |r| return r;
        if (x.render_missing) return error.NoRender;
        errdefer x.render_missing = true;
        const q = try x.send(Op.query_extension, 0, &.{6}, "RENDER");
        const qr = try x.reply(q);
        defer x.gpa.free(qr);
        if (qr[8] == 0) return error.NoRender;
        const op = qr[9];
        // QueryVersion 0.11 comes first, as the extension asks.
        const v = try x.send(op, 0, &.{ 0, 11 }, "");
        x.gpa.free(try x.reply(v));
        const f = try x.send(op, 1, &.{}, "");
        const fr = try x.reply(f);
        defer x.gpa.free(fr);
        const n = std.mem.readInt(u32, fr[8..12], .little);
        // Each PICTFORMINFO is 28 bytes: the id, the type, the depth, and
        // the shift and the mask of red, green, blue, and alpha.
        var i: usize = 0;
        while (i < n and 32 + (i + 1) * 28 <= fr.len) : (i += 1) {
            const e = fr[32 + i * 28 ..][0..28];
            const w = struct {
                fn at(b: *const [28]u8, o: usize) u16 {
                    return std.mem.readInt(u16, b[o..][0..2], .little);
                }
            };
            if (e[4] == 1 and e[5] == 32 and w.at(e, 8) == 16 and w.at(e, 12) == 8 and w.at(e, 16) == 0 and w.at(e, 20) == 24 and
                w.at(e, 10) == 0xff and w.at(e, 14) == 0xff and w.at(e, 18) == 0xff and w.at(e, 22) == 0xff)
            {
                x.render = .{ .opcode = op, .argb32 = std.mem.readInt(u32, e[0..4], .little) };
                return x.render.?;
            }
        }
        return error.NoRender;
    }

    /// A hand of ztk as a cursor of RENDER: the pixels go to a pixmap of
    /// depth 32 with premultiplied alpha, the pixmap becomes a picture,
    /// and the picture a cursor with the hot spot of the art.
    /// The cursor of a shape from the cursor theme of the user.
    fn themeCursor(x: *X11, shape: plat.Cursor) !u32 {
        _ = try x.renderInfo();
        const res = x.resources();
        defer if (res) |r| x.gpa.free(r);
        const text: []const u8 = if (res) |r| r[32..] else "";
        const name = x.opts.cursor_theme orelse xcursor.resource(text, "Xcursor.theme") orelse "default";
        const size: u32 = x.opts.cursor_size orelse if (xcursor.resource(text, "Xcursor.size")) |s|
            std.fmt.parseInt(u32, s, 10) catch 0
        else
            0;
        var pbuf: [4096]u8 = undefined;
        const theme: xcursor.Theme = .{
            .name = name,
            .size = if (size > 0) size else @intFromFloat(@round(24 * x.scale)),
            .path = x.opts.cursor_path orelse xcursor.defaultPath(&pbuf, x.opts.home),
        };
        const bytes = xcursor.find(x.gpa, readWhole, theme, xcursor.names[@backingInt(shape)]) orelse return error.NoThemeCursor;
        defer x.gpa.free(bytes);
        const img = xcursor.pick(bytes, theme.size) orelse return error.NoThemeCursor;
        const px = try x.gpa.dupe(u8, img.pixels);
        defer x.gpa.free(px);
        return x.argbCursor(img.width, img.height, img.hot, px);
    }

    /// The bytes of a file of the cursor theme, at most 4 MiB, or null.
    fn readWhole(gpa: std.mem.Allocator, path: []const u8) ?[]u8 {
        var pbuf: [4096]u8 = undefined;
        if (path.len >= pbuf.len) return null;
        @memcpy(pbuf[0..path.len], path);
        pbuf[path.len] = 0;
        const rc = linux.open(pbuf[0..path.len :0], .{ .CLOEXEC = true }, 0);
        if (isErr(rc)) return null;
        const fd: i32 = @intCast(rc);
        defer _ = linux.close(fd);
        var out: std.ArrayList(u8) = .empty;
        var buf: [16384]u8 = undefined;
        while (out.items.len < 4 << 20) {
            const n = linux.read(fd, &buf, buf.len);
            if (isErr(n)) {
                out.deinit(gpa);
                return null;
            }
            if (n == 0) break;
            out.appendSlice(gpa, buf[0..n]) catch {
                out.deinit(gpa);
                return null;
            };
        }
        return out.toOwnedSlice(gpa) catch null;
    }

    /// The text of the X resources (the property RESOURCE_MANAGER), from
    /// byte 32 on, or null. The caller frees all of it. The reply has up to 3
    /// bytes more, and a free of a shorter slice than the alloc is a fault.
    fn resources(x: *X11) ?[]u8 {
        const seq = x.send(Op.get_property, 0, &.{ x.root, 23, 31, 0, 1 << 16 }, "") catch return null;
        const r = x.reply(seq) catch return null;
        defer x.gpa.free(r);
        const n = std.mem.readInt(u32, r[16..20], .little);
        if (r[1] != 8 or 32 + @as(usize, n) > r.len) return null;
        return x.gpa.dupe(u8, r[0 .. 32 + n]) catch null;
    }

    fn handCursor(x: *X11, hand: art.Hand) !u32 {
        const pic = try art.draw(x.gpa, hand, art.sizeFor(x.scale));
        defer x.gpa.free(pic.pixels);
        var i: usize = 0;
        while (i < pic.pixels.len) : (i += 4) {
            const p = pic.pixels[i..][0..4];
            const a: u16 = p[3];
            const red: u8 = @intCast((@as(u16, p[0]) * a + 127) / 255);
            const green: u8 = @intCast((@as(u16, p[1]) * a + 127) / 255);
            const blue: u8 = @intCast((@as(u16, p[2]) * a + 127) / 255);
            p.* = .{ blue, green, red, p[3] };
        }
        return x.argbCursor(pic.width, pic.height, pic.hot, pic.pixels);
    }

    /// A cursor of RENDER from premultiplied pixels in the order blue,
    /// green, red, alpha.
    fn argbCursor(x: *X11, width: u32, height: u32, hot: [2]u32, pixels: []const u8) !u32 {
        const r = try x.renderInfo();
        // PutImage sends the pixels in one request.
        if (6 + @as(u64, width) * height > x.max_request) return error.CursorTooBig;
        const before = x.errors;
        const pix = x.newId();
        const gc = x.newId();
        const picture = x.newId();
        const cid = x.newId();
        const size = width | (height << 16);
        _ = try x.send(Op.create_pixmap, 32, &.{ pix, x.root, size }, "");
        _ = try x.send(Op.create_gc, 0, &.{ gc, pix, 0 }, "");
        _ = try x.send(Op.put_image, 2, &.{ pix, gc, size, 0, 32 << 8 }, pixels);
        _ = try x.send(r.opcode, 4, &.{ picture, pix, r.argb32, 0 }, ""); // CreatePicture
        _ = try x.send(r.opcode, 27, &.{ cid, picture, hot[0] | (hot[1] << 16) }, ""); // CreateCursor
        _ = x.send(r.opcode, 7, &.{picture}, "") catch {}; // FreePicture
        _ = x.send(Op.free_gc, 0, &.{gc}, "") catch {};
        _ = x.send(Op.free_pixmap, 0, &.{pix}, "") catch {};
        try x.sync();
        if (x.errors != before) return error.XError;
        return cid;
    }
};

/// An event of XInput for the finger `detail` of the device 9.
fn testFinger(opcode: u8, kind: u16, detail: u32, win: u32, px: f32, py: f32) [84]u8 {
    var b: [84]u8 = @splat(0);
    b[0] = generic;
    b[1] = opcode;
    std.mem.writeInt(u32, b[4..8], (84 - 32) / 4, .little);
    std.mem.writeInt(u16, b[8..10], kind, .little);
    std.mem.writeInt(u16, b[10..12], 2, .little);
    std.mem.writeInt(u32, b[12..16], 5000, .little);
    std.mem.writeInt(u32, b[16..20], detail, .little);
    std.mem.writeInt(u32, b[24..28], win, .little);
    std.mem.writeInt(i32, b[40..44], @intFromFloat(px * 65536), .little);
    std.mem.writeInt(i32, b[44..48], @intFromFloat(py * 65536), .little);
    std.mem.writeInt(u16, b[52..54], 9, .little);
    return b;
}

/// The reply of XIQueryDevice for the device 9, with a button class and a
/// touch class.
fn testDevice(seq: u16, mode: u8) [32 + 32]u8 {
    var b: [64]u8 = @splat(0);
    b[0] = 1;
    std.mem.writeInt(u16, b[2..4], seq, .little);
    b[4] = 8;
    b[8] = 1;
    b[32] = 9;
    b[38] = 2;
    b[40] = 3;
    b[44..47].* = "Pad".*;
    b[48] = 1;
    b[50] = 2;
    b[56] = 8;
    b[58] = 2;
    b[62] = mode;
    return b;
}

test "x11: each finger of a touch screen has its events" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    f.x.xi_opcode = 131;
    f.x.scale = 2;
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    // A finger, then a second one, and a key event between the long ones.
    var focus: [32]u8 = @splat(0);
    focus[0] = 9;
    std.mem.writeInt(u32, focus[4..8], f.xw.xid, .little);
    try f.put(&testFinger(131, xi.touch_begin, 70, f.xw.xid, 20.5, 40));
    try f.put(&testDevice(1, 1));
    try f.put(&focus);
    try f.put(&testFinger(131, xi.touch_begin, 71, f.xw.xid, 100, 50));
    try f.put(&testFinger(131, xi.touch_update, 70, f.xw.xid, 30, 44));
    try f.put(&testFinger(131, xi.touch_end, 70, f.xw.xid, 30, 44));
    // Other events of the extension, and of another one.
    try f.put(&testFinger(131, 6, 1, f.xw.xid, 1, 1));
    try f.put(&testFinger(150, xi.touch_begin, 1, f.xw.xid, 1, 1));
    try f.poll(&out);
    try t.expectEqual(@as(usize, 5), out.items.len);
    const a = out.items[0].touch;
    try t.expectEqual(event.TouchPhase.began, a.phase);
    try t.expectEqual(@as(f32, 10.25), a.x);
    try t.expectEqual(@as(f32, 20), a.y);
    try t.expectEqual(@as(u32, 0), a.id);
    try t.expect(out.items[1] == .focus);
    try t.expectEqual(@as(u32, 1), out.items[2].touch.id);
    try t.expectEqual(event.TouchPhase.moved, out.items[3].touch.phase);
    try t.expectEqual(event.TouchPhase.ended, out.items[4].touch.phase);
    try t.expectEqual(@as(u32, 5000), f.x.last_time);
    // The window goes away under the second finger.
    X11.dropFingers(f.x, &f.win);
    try t.expectEqual(event.TouchPhase.cancelled, f.x.events.items[0].touch.phase);
    try f.put(&testFinger(131, xi.touch_end, 71, f.xw.xid, 30, 44));
    try f.poll(&out);
    try t.expectEqual(@as(usize, 1), out.items.len);
}

test "x11: the fingers of a touchpad are no touch" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    f.x.xi_opcode = 131;
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    try f.put(&testFinger(131, xi.touch_begin, 70, f.xw.xid, 20, 40));
    try f.put(&testDevice(1, 2));
    try f.put(&testFinger(131, xi.touch_end, 70, f.xw.xid, 20, 40));
    try f.poll(&out);
    try t.expectEqual(@as(usize, 0), out.items.len);
}

test "x11: the window field of each kind of event" {
    var e: [32]u8 = @splat(0);
    std.mem.writeInt(u32, e[4..8], 0x111, .little);
    std.mem.writeInt(u32, e[8..12], 0x222, .little);
    std.mem.writeInt(u32, e[12..16], 0x333, .little);
    // KeyPress, with the bit of a SendEvent.
    e[0] = 2 | 0x80;
    try std.testing.expectEqual(@as(?u32, 0x333), eventWindow(&e));
    e[0] = 8;
    try std.testing.expectEqual(@as(?u32, 0x333), eventWindow(&e));
    e[0] = 9;
    try std.testing.expectEqual(@as(?u32, 0x111), eventWindow(&e));
    e[0] = 33;
    try std.testing.expectEqual(@as(?u32, 0x111), eventWindow(&e));
    e[0] = 22;
    try std.testing.expectEqual(@as(?u32, 0x222), eventWindow(&e));
    // MappingNotify has no window.
    e[0] = 34;
    try std.testing.expectEqual(@as(?u32, null), eventWindow(&e));
}

test "x11: the ClientMessage of _NET_WM_STATE" {
    const e = wmStateMessage(0x400001, 300, 1, 301, 0);
    try std.testing.expectEqual(@as(u8, 33), e[0]);
    try std.testing.expectEqual(@as(u8, 32), e[1]);
    try std.testing.expectEqual(@as(u32, 0x400001), std.mem.readInt(u32, e[4..8], .little));
    try std.testing.expectEqual(@as(u32, 300), std.mem.readInt(u32, e[8..12], .little));
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, e[12..16], .little));
    try std.testing.expectEqual(@as(u32, 301), std.mem.readInt(u32, e[16..20], .little));
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, e[20..24], .little));
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, e[24..28], .little));
}

test "x11: the SelectionNotify event with data and with no data" {
    const e = selectionNotify(7, 0x400001, 0x45, 0x46, 0x47);
    try std.testing.expectEqual(@as(u8, 31), e[0]);
    try std.testing.expectEqual(@as(u32, 7), std.mem.readInt(u32, e[4..8], .little));
    try std.testing.expectEqual(@as(u32, 0x400001), std.mem.readInt(u32, e[8..12], .little));
    try std.testing.expectEqual(@as(u32, 0x45), std.mem.readInt(u32, e[12..16], .little));
    try std.testing.expectEqual(@as(u32, 0x46), std.mem.readInt(u32, e[16..20], .little));
    try std.testing.expectEqual(@as(u32, 0x47), std.mem.readInt(u32, e[20..24], .little));
    const no = selectionNotify(7, 1, 2, 3, 0);
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, no[20..24], .little));
    try std.testing.expect(std.mem.allEqual(u8, no[24..], 0));
}

test "x11: the parts of an INCR transfer end with an empty part" {
    const total = 2 * incr_part + 10;
    var sent: usize = 0;
    var parts: usize = 0;
    while (true) : (parts += 1) {
        const n = nextPart(total, sent);
        sent += n;
        if (n == 0) break;
    }
    try std.testing.expectEqual(@as(usize, 3), parts);
    try std.testing.expectEqual(total, sent);
}

test "x11: each shape has a cursor, and grab and grabbing are hands of ztk" {
    // Xvfb in tests/x11-cursor.sh gives the display.
    const display = std.testing.environ.getAlloc(std.testing.allocator, "ZTK_X11_TEST_DISPLAY") catch return error.SkipZigTest;
    defer std.testing.allocator.free(display);
    // A search path with no theme, so the cursors do not depend on the
    // themes of the machine.
    const x = X11.init(std.testing.allocator, .{ .display = display, .cursor_path = "/nonexistent" }) catch return error.SkipZigTest;
    const p = x.platform();
    defer p.vtable.deinit(p.ptr);
    const w = try p.createWindow(.{ .title = "cursors", .size = .{ .w = 100, .h = 80 } });
    defer p.destroyWindow(w);
    for (std.enums.values(plat.Cursor)) |shape| p.setCursor(w, shape);
    try x.sync();
    try std.testing.expectEqual(@as(u32, 0), x.errors);
    for (x.cursors) |c| try std.testing.expect(c != 0);
    // Xvfb has RENDER, so the hands are pictures of ztk: cursors apart
    // from the glyph of the pointing hand and of the arrow.
    try std.testing.expect(x.render != null);
    const c = x.cursors;
    const at = struct {
        fn of(s: plat.Cursor) usize {
            return @backingInt(s);
        }
    };
    try std.testing.expect(c[at.of(.grab)] != c[at.of(.pointer)] and c[at.of(.grab)] != c[at.of(.default)]);
    try std.testing.expect(c[at.of(.grabbing)] != c[at.of(.pointer)] and c[at.of(.grabbing)] != c[at.of(.grab)]);
}

/// The width and the height in pixels of a SCREEN of the connection
/// setup: two CARD16 after the root, the colormap, the two pixels, and
/// the event mask.
fn screenPixels(screen: []const u8) geom.Size {
    if (screen.len < 24) return .{ .w = 0, .h = 0 };
    return .{ .w = std.mem.readInt(u16, screen[20..22], .little), .h = std.mem.readInt(u16, screen[22..24], .little) };
}

test "x11: the size of the screen in the connection setup" {
    var screen: [40]u8 = @splat(0);
    std.mem.writeInt(u16, screen[20..22], 1280, .little);
    std.mem.writeInt(u16, screen[22..24], 800, .little);
    try std.testing.expectEqual(geom.Size{ .w = 1280, .h = 800 }, screenPixels(&screen));
}

test "x11: the data of a drop, and a uri-list of links that becomes text" {
    const gpa = std.testing.allocator;
    const both: plat.DropTypes = .{ .files = true, .text = true };
    const f = try dropData(gpa, .files, "file:///a\r\nfile:///b\r\n", both);
    defer gpa.free(f.data);
    try std.testing.expect(f.files);
    try std.testing.expectEqualStrings("/a\x00/b", f.data);
    const l = try dropData(gpa, .files, "https://x.org/\r\n# c\r\nftp://y/\r\n", both);
    defer gpa.free(l.data);
    try std.testing.expect(!l.files);
    try std.testing.expectEqualStrings("https://x.org/\nftp://y/", l.data);
    const n = try dropData(gpa, .files, "https://x.org/\r\n", .{ .files = true });
    defer gpa.free(n.data);
    try std.testing.expect(n.files);
    try std.testing.expectEqualStrings("", n.data);
    const t = try dropData(gpa, .text, "hi", both);
    defer gpa.free(t.data);
    try std.testing.expectEqualStrings("hi", t.data);
}

/// A fake X server on a socket pair, for the drags: the test puts the
/// replies and the events, and `next` gives each request of the client.
const FakeServer = struct {
    x: *X11,
    fd: i32,
    win: Window = .{ .size = .{ .w = 200, .h = 100 }, .scale = 1 },
    xw: XWin = undefined,
    types: plat.DropTypes = .{ .files = true, .text = true },
    buf: [4096]u8 = undefined,

    fn init(f: *FakeServer) !void {
        var fds: [2]i32 = undefined;
        if (X11.isErr(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) return error.NoSocket;
        const x = try std.testing.allocator.create(X11);
        x.* = .{ .gpa = std.testing.allocator, .fd = fds[0], .opts = .{ .display = ":0" }, .root = 1, .sel_win = 0x500, .sel_prop = 400, .targets = 401, .incr = 402, .utf8_string = 313 };
        x.dnd = .{
            .aware = 300,
            .enter = 301,
            .position = 302,
            .status = 303,
            .leave = 304,
            .drop = 305,
            .finished = 306,
            .selection = 307,
            .type_list = 308,
            .action_copy = 309,
            .uri_list = 310,
            .text_utf8 = 311,
            .text_plain = 312,
            .utf8_string = 313,
        };
        f.* = .{ .x = x, .fd = fds[1] };
        f.xw = .{ .owner = x, .win = &f.win, .xid = 0x501, .gc = 0, .atlas = Atlas.init(std.testing.allocator), .drop_types = f.types };
        try x.wins.append(x.gpa, &f.xw);
        // The target is the left half of the window.
        x.drop_test = .{ .ctx = f, .call = half };
    }

    fn half(ctx: *anyopaque, _: *Window, px: f32, _: f32, _: plat.DropTypes) plat.DropTypes {
        const f: *FakeServer = @ptrCast(@alignCast(ctx));
        return if (px < 100) f.types else .{};
    }

    fn deinit(f: *FakeServer) void {
        _ = linux.close(f.fd);
        f.x.wins.clearRetainingCapacity();
        f.xw.atlas.deinit();
        f.x.deinit();
    }

    fn put(f: *FakeServer, b: []const u8) !void {
        if (linux.write(f.fd, b.ptr, b.len) != b.len) return error.ShortWrite;
    }

    /// The reply of TranslateCoordinates to the request `seq`.
    fn point(f: *FakeServer, seq: u16, px: i16, py: i16) !void {
        var r: [32]u8 = @splat(0);
        r[0] = 1;
        std.mem.writeInt(u16, r[2..4], seq, .little);
        std.mem.writeInt(i16, r[12..14], px, .little);
        std.mem.writeInt(i16, r[14..16], py, .little);
        try f.put(&r);
    }

    /// The next request of the client, or null when none waits.
    fn next(f: *FakeServer) !?[]const u8 {
        var pfd = [1]linux.pollfd{.{ .fd = f.fd, .events = linux.POLL.IN, .revents = 0 }};
        if (linux.poll(&pfd, 1, 0) != 1) return null;
        try f.get(f.buf[0..4]);
        const n = @as(usize, std.mem.readInt(u16, f.buf[2..4], .little)) * 4;
        try f.get(f.buf[4..n]);
        return f.buf[0..n];
    }

    fn get(f: *FakeServer, out: []u8) !void {
        var at: usize = 0;
        while (at < out.len) {
            const n = linux.read(f.fd, out[at..].ptr, out.len - at);
            if (X11.isErr(n) or n == 0) return error.ShortRead;
            at += n;
        }
    }

    /// The event of the next SendEvent of the client, after other requests.
    fn sent(f: *FakeServer) !?[32]u8 {
        while (try f.next()) |r| if (r[0] == Op.send_event) return r[12..44].*;
        return null;
    }

    fn message(f: *FakeServer, typ: u32, l: [5]u32) !void {
        try f.put(&xdnd.clientMessage(f.xw.xid, typ, l));
    }

    fn position(f: *FakeServer, px: i16, py: i16) !void {
        try f.message(f.x.dnd.position, .{ 0x600, 0, 0, 0, f.x.dnd.action_copy });
        try f.point(f.x.seq + 1, px, py);
    }

    /// The enter of the source 0x600 with two types, or 0 for none.
    fn enter(f: *FakeServer, t1: u32, t2: u32) !void {
        try f.message(f.x.dnd.enter, .{ 0x600, 5 << 24, t1, t2, 0 });
        var none: std.ArrayListUnmanaged(Event) = .empty;
        defer none.deinit(std.testing.allocator);
        try f.poll(&none);
    }

    /// The reply of GetProperty of format 8 to the request `seq`.
    fn property(f: *FakeServer, seq: u16, typ: u32, data: []const u8) !void {
        var r: [32 + 64]u8 = @splat(0);
        const n = X11.pad4(data.len);
        r[0] = 1;
        r[1] = 8;
        std.mem.writeInt(u16, r[2..4], seq, .little);
        std.mem.writeInt(u32, r[4..8], @intCast(n / 4), .little);
        std.mem.writeInt(u32, r[8..12], typ, .little);
        std.mem.writeInt(u32, r[16..20], @intCast(data.len), .little);
        @memcpy(r[32..][0..data.len], data);
        try f.put(r[0 .. 32 + n]);
    }

    /// A PropertyNotify of `sel_prop` of the window with a new value.
    fn newValue(f: *FakeServer) !void {
        var e: [32]u8 = @splat(0);
        e[0] = 28;
        std.mem.writeInt(u32, e[4..8], f.xw.xid, .little);
        std.mem.writeInt(u32, e[8..12], f.x.sel_prop, .little);
        try f.put(&e);
    }

    /// A drag of text over the target, and its drop. The client asks for
    /// the data, and the poll returns with no event of the drop.
    fn dropText(f: *FakeServer, out: *std.ArrayListUnmanaged(Event)) !void {
        const t = std.testing;
        const d = f.x.dnd;
        try f.enter(d.utf8_string, 0);
        try f.position(40, 20);
        try f.poll(out);
        try f.message(d.drop, .{ 0x600, 0, 77, 0, 0 });
        try f.poll(out);
        try t.expectEqual(@as(usize, 0), out.items.len);
        var found = false;
        while (try f.next()) |r| if (r[0] == Op.convert_selection) {
            found = true;
            const w = struct {
                fn at(b: []const u8, i: usize) u32 {
                    return std.mem.readInt(u32, b[4 + 4 * i ..][0..4], .little);
                }
            }.at;
            try t.expectEqual(f.xw.xid, w(r, 0));
            try t.expectEqual(d.selection, w(r, 1));
            try t.expectEqual(d.utf8_string, w(r, 2));
            try t.expectEqual(@as(u32, 77), w(r, 4));
        };
        try t.expect(found);
    }

    fn poll(f: *FakeServer, out: *std.ArrayListUnmanaged(Event)) !void {
        out.clearRetainingCapacity();
        try X11.vPoll(f.x, std.testing.allocator, out);
    }
};

test "x11: the events that come during the handler of a queued event stay in order" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    const d = f.x.dnd;
    // An enter, a position, and a LeaveNotify wait in the list. The
    // position reads a reply, and 41 events are in front of it.
    var pointer: [32]u8 = @splat(0);
    pointer[0] = 8;
    std.mem.writeInt(u32, pointer[12..16], f.xw.xid, .little);
    const position: [5]u32 = .{ 0x600, 0, 0, 0, d.action_copy };
    try f.x.queued.append(f.x.gpa, xdnd.clientMessage(f.xw.xid, d.enter, .{ 0x600, 5 << 24, d.uri_list, 0, 0 }));
    try f.x.queued.append(f.x.gpa, xdnd.clientMessage(f.xw.xid, d.position, position));
    try f.x.queued.append(f.x.gpa, pointer);
    try f.message(d.position, position);
    var focus: [32]u8 = @splat(0);
    focus[0] = 9;
    std.mem.writeInt(u32, focus[4..8], f.xw.xid, .little);
    for (0..40) |_| try f.put(&focus);
    try f.point(2, 10, 20);
    try f.point(4, 11, 20);
    try f.poll(&out);
    try t.expectEqual(@as(usize, 43), out.items.len);
    try t.expectEqual(event.DropPhase.enter, out.items[0].drop.phase);
    try t.expect(out.items[1] == .leave);
    try t.expectEqual(event.DropPhase.over, out.items[2].drop.phase);
    try t.expectEqual(@as(f32, 11), out.items[2].drop.x);
    for (out.items[3..]) |e| try t.expect(e == .focus);
    try t.expectEqual(@as(usize, 0), f.x.queued.items.len);
}

test "x11: the place of a window comes from the server, and a move has it at once" {
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    const t = std.testing;
    const x = f.x;
    f.win.impl = &f.xw;
    x.net_frame_extents = 350;
    x.scale = 2;
    // The client area is at 14 64 and the frame has 4 at the left and 44 on top.
    try f.point(x.seq + 1, 14, 64);
    var r: [48]u8 = @splat(0);
    r[0] = 1;
    r[1] = 32;
    // 4 words of the type CARDINAL (6).
    r[4] = 4;
    r[8] = 6;
    r[16] = 4;
    std.mem.writeInt(u16, r[2..4], x.seq + 2, .little);
    for ([_]u32{ 4, 4, 44, 4 }, 0..) |v, i| std.mem.writeInt(u32, r[32 + 4 * i ..][0..4], v, .little);
    try f.put(&r);
    const o = X11.vWindowOrigin(x, &f.win).?;
    try t.expectEqual(geom.Point{ .x = 7, .y = 32 }, o.client);
    try t.expectEqual(geom.Point{ .x = 5, .y = 10 }, o.frame);
    while (try f.next()) |_| {}

    // The hints keep the least size and get the place. A place can be negative.
    X11.vSetMinSize(x, &f.win, .{ .w = 50, .h = 40 });
    _ = try f.next();
    X11.vMoveWindow(x, &f.win, .{ .x = -3, .y = 100 });
    const hints = (try f.next()).?;
    try t.expectEqual(Op.change_property, hints[0]);
    const w = std.mem.bytesAsSlice(u32, hints[24..]);
    try t.expectEqual(@as(u32, 17), w[0]);
    try t.expectEqual(@as(i32, -6), @as(i32, @bitCast(w[1])));
    try t.expectEqual(@as(u32, 200), w[2]);
    try t.expectEqual(@as(u32, 100), w[5]);
    const move = (try f.next()).?;
    try t.expectEqual(Op.configure_window, move[0]);
    try t.expectEqual(@as(u32, 3), std.mem.readInt(u32, move[8..12], .little));
    try t.expectEqual(geom.Point{ .x = -1, .y = 122 }, X11.vWindowOrigin(x, &f.win).?.client);

    // The window manager says that the window moved: the next question goes to the server.
    var e: [32]u8 = @splat(0);
    e[0] = 22 | 0x80;
    std.mem.writeInt(u32, e[8..12], f.xw.xid, .little);
    std.mem.writeInt(u16, e[20..22], 400, .little);
    std.mem.writeInt(u16, e[22..24], 200, .little);
    x.handle(&e);
    try t.expectEqual(null, f.xw.place);
}

test "x11: a drop is accepted only over a drop target" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    const d = f.x.dnd;
    try f.enter(d.uri_list, 0);
    try f.position(150, 20);
    try f.poll(&out);
    try t.expectEqual(@as(usize, 0), out.items.len);
    try t.expectEqual(@as(u32, 2), xdnd.word(&(try f.sent()).?, 1));
    // Over the target, and off it again.
    try f.position(40, 20);
    try f.poll(&out);
    try t.expectEqual(event.DropPhase.enter, out.items[0].drop.phase);
    try t.expectEqual(@as(f32, 40), out.items[0].drop.x);
    try t.expectEqual(@as(u32, 3), xdnd.word(&(try f.sent()).?, 1));
    try f.position(150, 20);
    try f.poll(&out);
    try t.expectEqual(@as(usize, 1), out.items.len);
    try t.expectEqual(event.DropPhase.leave, out.items[0].drop.phase);
    try t.expectEqual(@as(u32, 2), xdnd.word(&(try f.sent()).?, 1));
    // A drop off the target fails, with no event.
    try f.message(d.drop, .{ 0x600, 0, 9, 0, 0 });
    try f.poll(&out);
    try t.expectEqual(@as(usize, 0), out.items.len);
    const fin = (try f.sent()).?;
    try t.expectEqual(d.finished, X11.rd32(&fin, 8));
    try t.expectEqual(@as(u32, 0), xdnd.word(&fin, 1));
}

test "x11: the type to read is a type of the target under the pointer" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    const d = f.x.dnd;
    try f.enter(d.uri_list, d.utf8_string);
    f.types = .{ .text = true };
    try f.position(40, 20);
    try f.poll(&out);
    try t.expectEqual(d.utf8_string, f.x.dnd_choice.?.target);
    f.types = .{ .files = true };
    try f.position(41, 20);
    try f.poll(&out);
    try t.expectEqual(d.uri_list, f.x.dnd_choice.?.target);
    // With no drop test, the types of the window count.
    f.x.drop_test = null;
    try f.position(150, 20);
    try f.poll(&out);
    try t.expectEqual(event.DropPhase.over, out.items[0].drop.phase);
    try t.expectEqual(d.uri_list, f.x.dnd_choice.?.target);
}

test "x11: a drop has the point of the last position, in logical pixels" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    f.x.scale = 2;
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    const d = f.x.dnd;
    try f.enter(d.utf8_string, 0);
    // The device pixel 150 is on the target, which ends at 100.
    try f.position(150, 40);
    try f.poll(&out);
    try t.expectEqual(@as(f32, 75), out.items[0].drop.x);
    try f.message(d.drop, .{ 0x600, 0, 9, 0, 0 });
    try f.poll(&out);
    try f.put(&selectionNotify(9, f.xw.xid, d.selection, d.utf8_string, f.x.sel_prop));
    try f.property(f.x.seq + 1, d.utf8_string, "hello");
    try f.poll(&out);
    try t.expectEqual(event.DropPhase.drop, out.items[0].drop.phase);
    try t.expectEqual(@as(f32, 75), out.items[0].drop.x);
    try t.expectEqual(@as(f32, 20), out.items[0].drop.y);
    try t.expectEqualStrings("hello", out.items[0].drop.text);
}

test "x11: a drop of an unknown source fails, and a dead source ends its drag" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    const d = f.x.dnd;
    try f.message(d.drop, .{ 0x700, 0, 9, 0, 0 });
    try f.poll(&out);
    try t.expectEqual(@as(usize, 0), out.items.len);
    const fin = (try f.sent()).?;
    try t.expectEqual(@as(u32, 0x700), X11.rd32(&fin, 4));
    try t.expectEqual(d.finished, X11.rd32(&fin, 8));
    try t.expectEqual(@as(u32, 0), xdnd.word(&fin, 1));
    try f.enter(d.uri_list, 0);
    try f.position(40, 20);
    try f.poll(&out);
    var gone: [32]u8 = @splat(0);
    gone[0] = 17;
    std.mem.writeInt(u32, gone[4..8], 0x600, .little);
    std.mem.writeInt(u32, gone[8..12], 0x600, .little);
    try f.put(&gone);
    try f.poll(&out);
    try t.expectEqual(@as(usize, 1), out.items.len);
    try t.expectEqual(event.DropPhase.leave, out.items[0].drop.phase);
    try t.expect(!f.x.dnd_inside and f.x.dnd_source == 0);
}

test "x11: the data of a drop comes with the events, in one property" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    const d = f.x.dnd;
    try f.dropText(&out);
    try f.put(&selectionNotify(77, f.xw.xid, d.selection, d.utf8_string, f.x.sel_prop));
    try f.property(f.x.seq + 1, d.utf8_string, "hello");
    try f.poll(&out);
    try t.expectEqual(@as(usize, 1), out.items.len);
    try t.expectEqual(event.DropPhase.drop, out.items[0].drop.phase);
    try t.expectEqualStrings("hello", out.items[0].drop.text);
    try t.expectEqual(@as(f32, 40), out.items[0].drop.x);
    const fin = (try f.sent()).?;
    try t.expectEqual(d.finished, X11.rd32(&fin, 8));
    try t.expectEqual(@as(u32, 1), xdnd.word(&fin, 1));
    try t.expect(f.x.drop_read == null);
}

test "x11: the data of a drop in parts" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    const d = f.x.dnd;
    try f.dropText(&out);
    try f.put(&selectionNotify(77, f.xw.xid, d.selection, d.utf8_string, f.x.sel_prop));
    try f.property(f.x.seq + 1, f.x.incr, "size");
    try f.poll(&out);
    for ([_][]const u8{ "one ", "two" }) |part| {
        try f.newValue();
        try f.property(f.x.seq + 1, d.utf8_string, part);
        try f.poll(&out);
        try t.expectEqual(@as(usize, 0), out.items.len);
        try t.expect(try f.sent() == null);
    }
    try f.newValue();
    try f.property(f.x.seq + 1, d.utf8_string, "");
    try f.poll(&out);
    try t.expectEqualStrings("one two", out.items[0].drop.text);
    try t.expectEqual(@as(u32, 1), xdnd.word(&(try f.sent()).?, 1));
}

test "x11: a drop fails when its target is gone before the data" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    const d = f.x.dnd;
    try f.dropText(&out);
    f.types = .{};
    try f.put(&selectionNotify(77, f.xw.xid, d.selection, d.utf8_string, f.x.sel_prop));
    try f.property(f.x.seq + 1, d.utf8_string, "hello");
    try f.poll(&out);
    try t.expectEqual(event.DropPhase.leave, out.items[0].drop.phase);
    try t.expectEqual(@as(u32, 0), xdnd.word(&(try f.sent()).?, 1));
}

test "x11: a drop fails when the source has no data or gives no answer" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    const d = f.x.dnd;
    for (0..2) |i| {
        try f.dropText(&out);
        if (i == 0) {
            try f.put(&selectionNotify(77, f.xw.xid, d.selection, d.utf8_string, 0));
        } else {
            // The wait ends at the deadline of the read.
            f.x.drop_read.?.deadline_us = X11.nowUs() + 1000;
            X11.vWait(f.x, null);
        }
        try f.poll(&out);
        try t.expectEqual(@as(usize, 1), out.items.len);
        try t.expectEqual(event.DropPhase.leave, out.items[0].drop.phase);
        const fin = (try f.sent()).?;
        try t.expectEqual(d.finished, X11.rd32(&fin, 8));
        try t.expectEqual(@as(u32, 0), xdnd.word(&fin, 1));
        try t.expect(f.x.drop_read == null);
    }
}

test "x11: the data of a drag out of a window, and its types" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    const x = f.x;
    const d = x.dnd;
    x.drag_out = .{ .uris = "file:///a\r\n", .text = "" };
    try t.expectEqual([3]u32{ d.uri_list, 0, 0 }, x.dragTypes());
    try t.expect(try x.answer(0x600, d.selection, d.uri_list, 77));
    const r = (try f.next()).?;
    try t.expectEqual(@as(u8, Op.change_property), r[0]);
    try t.expectEqual(@as(u32, 0x600), std.mem.readInt(u32, r[4..8], .little));
    try t.expectEqual(d.uri_list, std.mem.readInt(u32, r[12..16], .little));
    try t.expectEqualStrings("file:///a\r\n", r[24..][0..11]);
    // A type that the drag does not have, and a drag that ended.
    try t.expect(!try x.answer(0x600, d.selection, d.utf8_string, 77));
    x.drag_out = .{ .uris = "u", .text = "t" };
    try t.expectEqual([3]u32{ d.uri_list, d.text_utf8, d.utf8_string }, x.dragTypes());
    x.drag_out = null;
    try t.expect(!try x.answer(0x600, d.selection, d.uri_list, 77));
    try t.expect(try f.next() == null);
}

test "x11: a drag of the same app gets the move that it asks for" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    const x = f.x;
    x.dnd.action_move = 315;
    const d = x.dnd;
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    // Another app proposes a move, and gets a copy.
    try f.enter(d.utf8_string, 0);
    try f.message(d.position, .{ 0x600, 0, 0, 0, d.action_move });
    try f.point(x.seq + 1, 40, 20);
    try f.poll(&out);
    try t.expectEqual(d.action_copy, xdnd.word(&(try f.sent()).?, 4));
    try f.message(d.leave, .{ 0x600, 0, 0, 0, 0 });
    try f.poll(&out);
    // `button` 0: `dragStep` does no work.
    x.drag_out = .{ .uris = "", .text = "t", .allow_move = true };
    defer x.drag_out = null;
    try f.message(d.enter, .{ x.sel_win, 5 << 24, d.utf8_string, 0, 0 });
    try f.poll(&out);
    for ([_]u32{ d.action_copy, d.action_move }) |action| {
        try f.message(d.position, .{ x.sel_win, 0, 0, 0, action });
        try f.point(x.seq + 1, 40, 20);
        try f.poll(&out);
        try t.expectEqual(action, xdnd.word(&(try f.sent()).?, 4));
    }
    try f.message(d.drop, .{ x.sel_win, 0, 77, 0, 0 });
    try f.poll(&out);
    try t.expectEqual(d.action_move, x.drop_read.?.action);
    x.dropDone(false);
    const e = (try f.sent()).?;
    try t.expectEqual(@as(u32, 0), xdnd.word(&e, 1));
    x.drop_read = .{ .xw = &f.xw, .source = x.sel_win, .choice = .{ .target = d.utf8_string, .kind = .text }, .want = .{ .text = true }, .at = .{ 40, 20 }, .deadline_us = 0, .action = d.action_move };
    try x.drop_read.?.data.appendSlice(x.gpa, "t");
    x.dropDone(true);
    const ok = (try f.sent()).?;
    try t.expectEqual(@as(u32, 1), xdnd.word(&ok, 1));
    try t.expectEqual(d.action_move, xdnd.word(&ok, 2));
}

test "x11: a drag waits for a silent target with the event loop free, and ends" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    const x = f.x;
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    x.drag_out = .{ .uris = "", .text = "t", .xw = &f.xw, .button = 1, .down = false };
    defer x.drag_out = null;
    const d = &x.drag_out.?;
    const target: xdndsrc.Target = .{ .win = 7, .dest = 7, .version = 5 };
    d.src = .{ .atoms = x.dnd, .window = x.sel_win, .types = x.dragTypes(), .target = target, .phase = .dropped };
    d.deadline_us = X11.nowUs() + 60_000_000;
    // The poll returns, and the core gets a motion after the release.
    var e: [32]u8 = @splat(0);
    e[0] = 6;
    std.mem.writeInt(u32, e[12..16], f.xw.xid, .little);
    try f.put(&e);
    try f.poll(&out);
    try t.expect(out.items.len == 1 and out.items[0] == .motion);
    try t.expect(!d.over);
    // The window goes away: the target can still read the data.
    x.dragWindowGone(d);
    try t.expect(d.src.phase == .dropped);
    // The end of the wait.
    d.deadline_us = 0;
    try f.poll(&out);
    try t.expect(d.over and d.src.result == .none);
    // Only the first wait returns at once.
    X11.vWait(x, null);
    try t.expect(d.woke);
}

test "x11: a drag ends when its window goes away before the release" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    const x = f.x;
    x.drag_out = .{ .uris = "", .text = "t", .xw = &f.xw, .button = 1 };
    defer x.drag_out = null;
    const d = &x.drag_out.?;
    d.src = .{ .atoms = x.dnd, .window = x.sel_win, .types = x.dragTypes(), .target = .{ .win = 7, .dest = 7, .version = 5 } };
    // The reply of the GetInputFocus of `sync`, after two ungrabs.
    try f.point(x.seq + 3, 0, 0);
    x.dragWindowGone(d);
    try t.expect(d.over and d.xw == null and d.src.result == .none);
    const e = (try f.sent()).?;
    try t.expectEqual(x.dnd.leave, std.mem.readInt(u32, e[8..12], .little));
}

test "x11: the text of the resources can have each length" {
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    const text = "Xft.dpi: 192";
    for (text.len - 4..text.len + 1) |len| {
        const n = X11.pad4(len);
        var r: [32 + text.len]u8 = @splat(0);
        r[0] = 1;
        r[1] = 8;
        std.mem.writeInt(u16, r[2..4], f.x.seq +% 1, .little);
        std.mem.writeInt(u32, r[4..8], @intCast(n / 4), .little);
        std.mem.writeInt(u32, r[16..20], @intCast(len), .little);
        @memcpy(r[32..][0..len], text[0..len]);
        try f.put(r[0 .. 32 + n]);
        const got = f.x.resources() orelse return error.NoResources;
        defer f.x.gpa.free(got);
        try std.testing.expectEqualStrings(text[0..len], got[32..]);
    }
}

test "x11: the mode of a focus event tells of a grab" {
    var e: [32]u8 = @splat(0);
    e[0] = 10;
    try std.testing.expect(!X11.grabFocus(&e));
    e[8] = 1;
    try std.testing.expect(X11.grabFocus(&e));
    e[0] = 6;
    try std.testing.expect(!X11.grabFocus(&e));
}

/// A thread that answers the requests of the client as an X server does,
/// for the loop of `runDrag`. The pointer is over the window `child`: the
/// window of the test, or a target of another client, which `mode` runs.
const DragServer = struct {
    f: *FakeServer,
    seq: u16 = 0,
    child: u32 = 0x700,
    mode: enum { finish, silent, no_drop, no_status } = .finish,
    owner: u32 = 0,
    value: [512]u8 = undefined,
    value_len: usize = 0,
    value_type: u32 = 0,
    /// The requests with no reply that the tests check, with the type of
    /// a SendEvent.
    log: [256]u32 = undefined,
    n: usize = 0,

    const Kind = enum(u32) { ungrab_keyboard = 1, ungrab_pointer = 2, watch = 3, own = 4, give_up = 5 };

    fn run(s: *DragServer) void {
        while (s.request() catch false) {}
    }

    fn note(s: *DragServer, v: u32) void {
        if (s.n < s.log.len) s.log[s.n] = v;
        s.n += 1;
    }

    fn w32(b: []const u8, i: usize) u32 {
        return std.mem.readInt(u32, b[4 + 4 * i ..][0..4], .little);
    }

    fn reply(s: *DragServer, r: *[32]u8) !void {
        r[0] = 1;
        std.mem.writeInt(u16, r[2..4], s.seq, .little);
        try s.f.put(r);
    }

    fn notify(s: *DragServer, code: u8, words: []const u32) !void {
        var e: [32]u8 = @splat(0);
        e[0] = code;
        for (words, 0..) |w, i| std.mem.writeInt(u32, e[4 + 4 * i ..][0..4], w, .little);
        try s.f.put(&e);
    }

    fn request(s: *DragServer) !bool {
        const f = s.f;
        const x = f.x;
        const d = x.dnd;
        var b: [4096]u8 = undefined;
        try f.get(b[0..4]);
        const len = @as(usize, std.mem.readInt(u16, b[2..4], .little)) * 4;
        try f.get(b[4..len]);
        s.seq +%= 1;
        var r: [32]u8 = @splat(0);
        switch (b[0]) {
            Op.grab_pointer, Op.grab_keyboard, Op.get_input_focus => try s.reply(&r),
            Op.ungrab_keyboard => s.note(@backingInt(Kind.ungrab_keyboard)),
            Op.ungrab_pointer => s.note(@backingInt(Kind.ungrab_pointer)),
            Op.change_window_attributes => s.note(@backingInt(Kind.watch)),
            Op.query_pointer => {
                std.mem.writeInt(i16, r[16..18], 40, .little);
                std.mem.writeInt(i16, r[18..20], 20, .little);
                std.mem.writeInt(u16, r[24..26], 0x100, .little);
                try s.reply(&r);
            },
            Op.translate_coordinates => {
                if (w32(&b, 1) == x.root) std.mem.writeInt(u32, r[8..12], s.child, .little);
                std.mem.writeInt(i16, r[12..14], 40, .little);
                std.mem.writeInt(i16, r[14..16], 20, .little);
                try s.reply(&r);
            },
            Op.get_selection_owner => {
                std.mem.writeInt(u32, r[8..12], s.owner, .little);
                try s.reply(&r);
            },
            Op.set_selection_owner => {
                s.owner = w32(&b, 0);
                s.note(@backingInt(if (s.owner == 0) Kind.give_up else Kind.own));
            },
            Op.get_property => {
                const prop = w32(&b, 1);
                var big: [32 + 512]u8 = @splat(0);
                var data: []const u8 = "";
                var typ: u32 = 0;
                if (prop == d.aware and w32(&b, 0) == s.child) {
                    data = &.{ 5, 0, 0, 0 };
                    typ = atom_atom;
                } else if (prop == x.sel_prop) {
                    data = s.value[0..s.value_len];
                    typ = s.value_type;
                }
                const n = X11.pad4(data.len);
                const format: u8 = if (typ == atom_atom or typ == x.incr) 32 else 8;
                big[0] = 1;
                big[1] = if (typ == 0) 0 else format;
                std.mem.writeInt(u16, big[2..4], s.seq, .little);
                std.mem.writeInt(u32, big[4..8], @intCast(n / 4), .little);
                std.mem.writeInt(u32, big[8..12], typ, .little);
                std.mem.writeInt(u32, big[16..20], @intCast(data.len / (format / 8)), .little);
                @memcpy(big[32..][0..data.len], data);
                try f.put(big[0 .. 32 + n]);
                if (prop == x.sel_prop and typ != 0) {
                    s.value_type = 0;
                    s.value_len = 0;
                    try s.notify(28, &.{ f.xw.xid, prop, 0, 1 });
                }
            },
            Op.change_property => if (w32(&b, 1) == x.sel_prop) {
                s.value_type = w32(&b, 2);
                s.value_len = w32(&b, 4) * (w32(&b, 3) / 8);
                @memcpy(s.value[0..s.value_len], b[24..][0..s.value_len]);
                try s.notify(28, &.{ w32(&b, 0), x.sel_prop, 0, 0 });
            },
            Op.convert_selection => try s.notify(30, &.{ w32(&b, 4), s.owner, w32(&b, 0), w32(&b, 1), w32(&b, 2), w32(&b, 3) }),
            Op.send_event => {
                const dest = w32(&b, 0);
                const e = b[12..44];
                const typ = std.mem.readInt(u32, e[8..12], .little);
                if (e[0] == 33) s.note(typ);
                if (dest == f.xw.xid or dest == x.sel_win) return s.pass(e);
                if (typ == d.position and s.mode != .no_status) {
                    try f.put(&xdnd.status(d, dest, x.sel_win, if (s.mode == .no_drop) 0 else d.action_copy));
                } else if (typ == d.drop and s.mode == .finish) {
                    try f.put(&xdnd.finished(d, dest, x.sel_win, d.action_copy));
                }
            },
            else => {},
        }
        return true;
    }

    fn pass(s: *DragServer, e: *[32]u8) !bool {
        e[0] |= 0x80;
        try s.f.put(e);
        return true;
    }

    /// The place of a request in the log after `from`, or an error.
    fn find(s: *DragServer, v: u32, from: usize) !usize {
        return if (std.mem.indexOfScalarPos(u32, s.log[0..s.n], from, v)) |i| i else error.NoRequest;
    }

    fn kind(k: Kind) u32 {
        return @backingInt(k);
    }
};

/// One drag through `runDrag` with a `DragServer`. `act` runs before each
/// pass of the loop, with the number of the pass.
const DragRun = struct {
    f: FakeServer = undefined,
    s: DragServer = undefined,
    out: std.ArrayListUnmanaged(Event) = .empty,
    step: usize = 0,
    act: *const fn (r: *DragRun, step: usize) anyerror!bool = undefined,
    failed: ?anyerror = null,

    fn init(r: *DragRun) !void {
        r.* = .{};
        try r.f.init();
        const x = r.f.x;
        x.dnd.action_move = 315;
        x.dnd.proxy = 316;
        x.last_time = 5;
        // No cursor of the theme, which needs more of a server.
        x.cursors = @splat(77);
        r.s = .{ .f = &r.f };
    }

    fn deinit(r: *DragRun) void {
        r.out.deinit(std.testing.allocator);
        r.f.deinit();
    }

    fn drag(r: *DragRun, d: plat.DragData, act: *const fn (r: *DragRun, step: usize) anyerror!bool) !plat.DragAction {
        r.act = act;
        const thread = try std.Thread.spawn(.{}, DragServer.run, .{&r.s});
        var data = d;
        data.pump = .{ .ctx = r, .call = pump };
        const action = r.f.x.dragOut(&r.f.xw, data);
        // The server has each request before its answer to this one.
        r.f.x.sync() catch {};
        _ = linux.shutdown(r.f.fd, linux.SHUT.RDWR);
        thread.join();
        if (r.failed) |e| return e;
        return action;
    }

    fn pump(ctx: *anyopaque) bool {
        const r: *DragRun = @ptrCast(@alignCast(ctx));
        defer r.step += 1;
        const go = r.act(r, r.step) catch |e| {
            r.failed = e;
            return false;
        };
        if (!go) return false;
        if (r.step > 300) {
            r.failed = error.NoEnd;
            return false;
        }
        const x = r.f.x;
        X11.vWait(x, 10_000);
        X11.vPoll(x, std.testing.allocator, &r.out) catch return false;
        return true;
    }

    /// A key or a button event of the window: KeyPress 2, KeyRelease 3,
    /// ButtonPress 4, ButtonRelease 5.
    fn input(r: *DragRun, code: u8, detail: u8) !void {
        var e: [32]u8 = @splat(0);
        e[0] = code;
        e[1] = detail;
        std.mem.writeInt(u32, e[4..8], 9, .little);
        std.mem.writeInt(u32, e[12..16], r.f.xw.xid, .little);
        try r.f.put(&e);
    }

    fn count(r: *DragRun, tag: std.meta.Tag(Event)) usize {
        var n: usize = 0;
        for (r.out.items) |e| if (e == tag) {
            n += 1;
        };
        return n;
    }
};

test "x11: a drag to another app ends with its action, and gives up the selection" {
    const t = std.testing;
    var r: DragRun = undefined;
    try r.init();
    defer r.deinit();
    const action = try r.drag(.{ .text = "t" }, struct {
        fn act(q: *DragRun, step: usize) !bool {
            // A key and another button do not reach the core.
            if (step == 3) for ([_]u8{ 2, 3, 4, 5, 8 }) |code| try q.input(code, if (code < 4) 40 else 3);
            if (step == 8) {
                for ([_]std.meta.Tag(Event){ .key, .button, .leave }) |tag| try t.expectEqual(@as(usize, 0), q.count(tag));
                // The core gets the release of a key from before the drag.
                q.f.x.held[41] = true;
                try q.input(3, 41);
            }
            if (step == 10) try q.input(5, 1);
            return true;
        }
    }.act);
    try t.expectEqual(plat.DragAction.copy, action);
    try t.expectEqual(@as(usize, 1), r.count(.key));
    try t.expect(!r.f.x.held[41]);
    try t.expectEqual(@as(usize, 1), r.count(.button));
    const at = try r.s.find(DragServer.kind(.ungrab_pointer), 0);
    _ = try r.s.find(r.f.x.dnd.drop, at);
    _ = try r.s.find(DragServer.kind(.give_up), at);
}

test "x11: a target that never finishes blocks no input, and the drag ends at each time limit" {
    const t = std.testing;
    // 0: the wait after the drop. 1: the limit in all. 2: no status.
    for (0..3) |case| {
        var r: DragRun = undefined;
        try r.init();
        defer r.deinit();
        r.s.mode = if (case == 2) .no_status else .silent;
        const acts = struct {
            fn first(q: *DragRun, step: usize) !bool {
                const d = &q.f.x.drag_out.?;
                if (step == 3) try q.input(5, 1);
                // The grab ended at the release: input is free.
                if (step == 6) try q.input(2, 40);
                if (step == 8) {
                    try t.expect(!d.down and !d.over);
                    try t.expectEqual(@as(usize, 1), q.count(.key));
                    try t.expectEqual(@as(usize, 1), q.count(.button));
                    try t.expect(d.deadline_us > X11.nowUs() and d.deadline_us <= X11.nowUs() + finish_wait_us);
                    d.deadline_us = 0;
                }
                return true;
            }
            fn total(q: *DragRun, step: usize) !bool {
                const x = q.f.x;
                const d = &x.drag_out.?;
                if (step == 3) try q.input(5, 1);
                if (step == 6) {
                    // Progress moves the first limit, and never past the last.
                    d.limit_us = X11.nowUs() + 1000;
                    x.dragProgress();
                    try t.expectEqual(d.limit_us, d.deadline_us);
                }
                return true;
            }
        };
        try t.expectEqual(plat.DragAction.none, try r.drag(.{ .text = "t" }, if (case == 1) acts.total else acts.first));
        try t.expect(r.step < 100);
        const free = try r.s.find(DragServer.kind(.ungrab_keyboard), 0);
        if (case < 2) try t.expect(free < try r.s.find(r.f.x.dnd.drop, 0)) else {
            _ = try r.s.find(r.f.x.dnd.leave, free);
            try t.expectError(error.NoRequest, r.s.find(r.f.x.dnd.drop, 0));
        }
    }
}

test "x11: Escape ends a drag, and the release after it drops nothing" {
    const t = std.testing;
    var r: DragRun = undefined;
    try r.init();
    defer r.deinit();
    const x = r.f.x;
    x.keysyms = try t.allocator.dupe(u32, &.{ 0xff1b, 0 });
    x.min_key = 9;
    x.max_key = 9;
    x.per_key = 2;
    const action = try r.drag(.{ .text = "t" }, struct {
        fn act(q: *DragRun, step: usize) !bool {
            if (step == 3) try q.input(2, 9);
            if (step == 6) {
                try t.expect(q.f.x.drag_out.?.src.phase == .done and !q.f.x.drag_out.?.over);
                try q.input(5, 1);
            }
            return true;
        }
    }.act);
    try t.expectEqual(plat.DragAction.none, action);
    _ = try r.s.find(x.dnd.leave, 0);
    try t.expectError(error.NoRequest, r.s.find(x.dnd.drop, 0));
}

test "x11: a drag ends when its window is hidden, and the core gets the release" {
    const t = std.testing;
    var r: DragRun = undefined;
    try r.init();
    defer r.deinit();
    const action = try r.drag(.{ .text = "t" }, struct {
        fn act(q: *DragRun, step: usize) !bool {
            var e: [32]u8 = @splat(0);
            e[0] = 18;
            // Another window first.
            std.mem.writeInt(u32, e[8..12], if (step == 3) 0x999 else q.f.xw.xid, .little);
            if (step == 3 or step == 6) try q.f.put(&e);
            if (step == 5) try t.expect(q.f.x.drag_out.?.down);
            return true;
        }
    }.act);
    try t.expectEqual(plat.DragAction.none, action);
    try t.expect(r.step < 20);
    try t.expectEqual(@as(usize, 1), r.count(.button));
    _ = try r.s.find(r.f.x.dnd.leave, 0);
}

test "x11: a drag ends with the loop of the core, and sends its leave" {
    const t = std.testing;
    var r: DragRun = undefined;
    try r.init();
    defer r.deinit();
    const action = try r.drag(.{ .text = "t" }, struct {
        fn act(_: *DragRun, step: usize) !bool {
            return step < 4;
        }
    }.act);
    try t.expectEqual(plat.DragAction.none, action);
    _ = try r.s.find(r.f.x.dnd.leave, 0);
}

test "x11: a drag on the own window moves the text, in one part and with INCR" {
    const t = std.testing;
    const text: [200]u8 = @splat(0x61);
    for ([_]u16{ 1000, 20 }) |max| {
        var r: DragRun = undefined;
        try r.init();
        defer r.deinit();
        r.f.x.max_request = max;
        r.s.child = r.f.xw.xid;
        const action = try r.drag(.{ .text = &text, .allow_move = true }, struct {
            fn act(q: *DragRun, step: usize) !bool {
                if (step == 3) try q.input(5, 1);
                return true;
            }
        }.act);
        try t.expectEqual(plat.DragAction.move, action);
        try X11.vPoll(r.f.x, t.allocator, &r.out);
        var got: []const u8 = "";
        for (r.out.items) |e| if (e == .drop and e.drop.phase == .drop) {
            got = e.drop.text;
        };
        try t.expectEqualStrings(&text, got);
        try t.expectEqual(@as(usize, 0), r.f.x.transfers.items.len);
        // The own window keeps its event mask.
        try t.expectError(error.NoRequest, r.s.find(DragServer.kind(.watch), 0));
    }
}

test "x11: an INCR transfer ends when its requestor dies or stops" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    const x = f.x;
    x.max_request = 10;
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(t.allocator);
    const text: [200]u8 = @splat(0x61);
    try x.giveData(0x600, 77, 313, &text, false);
    try x.giveData(0x601, 77, 313, &text, false);
    // One mask with both events, for each window.
    const r = (try f.next()).?;
    try t.expectEqual(property_change | structure_notify, std.mem.readInt(u32, r[12..16], .little));
    var e: [32]u8 = @splat(0);
    e[0] = 17;
    std.mem.writeInt(u32, e[8..12], 0x600, .little);
    try f.put(&e);
    try f.poll(&out);
    try t.expectEqual(@as(usize, 1), x.transfers.items.len);
    x.transfers.items[0].deadline_us = 0;
    try f.poll(&out);
    try t.expectEqual(@as(usize, 0), x.transfers.items.len);
}

test "x11: a cut property is no data of a drop" {
    const t = std.testing;
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    var r: [32]u8 = @splat(0);
    r[0] = 1;
    r[1] = 8;
    std.mem.writeInt(u16, r[2..4], f.x.seq + 1, .little);
    std.mem.writeInt(u32, r[8..12], 313, .little);
    std.mem.writeInt(u32, r[12..16], 1, .little);
    try f.put(&r);
    var data: std.ArrayListUnmanaged(u8) = .empty;
    defer data.deinit(t.allocator);
    try t.expectError(error.TooLarge, f.x.getProperty(f.xw.xid, t.allocator, &data));
}

/// The core of the test of the screen readers: each window has its node.
fn testNode(_: *anyopaque, w: *Window) ?plat.AccessNode {
    return .{ .id = @intCast(w.size.w), .role = "window", .name = "", .rect = .{}, .parent = null };
}
fn testNodes(ctx: *anyopaque, w: *Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(plat.AccessNode)) void {
    out.append(gpa, testNode(ctx, w).?) catch {};
}

test "x11: a screen reader hears the active window, and not the grab of a key" {
    var f: FakeServer = undefined;
    try f.init();
    defer f.deinit();
    f.win.size.w = 0x30;
    f.win.impl = &f.xw;
    var wire: atspi.Wire = .{};
    try wire.init(.{ .ctx = f.x, .call = testNodes, .root = testNode }, .{ .ctx = f.x, .list = X11.a11yWindows, .title = X11.a11yTitle, .active = X11.a11yActive });
    defer wire.deinit();
    f.x.a11y = &wire.bridge;
    defer f.x.a11y = null;
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(std.testing.allocator);
    var heard: [1024]u8 = undefined;

    const focus = struct {
        /// FocusIn (9) or FocusOut (10) of the window, with its mode.
        fn send(s: *FakeServer, code: u8, mode: u8) !void {
            var e: [32]u8 = @splat(0);
            e[0] = code;
            std.mem.writeInt(u32, e[4..8], 0x501, .little);
            e[8] = mode;
            try s.put(&e);
        }
    }.send;
    try focus(&f, 9, 0);
    try f.poll(&out);
    try std.testing.expectEqualStrings("0_30 Activate  0 0\n0_30 StateChanged active 1 0\n", try wire.heard(&heard));
    try std.testing.expect(X11.a11yActive(f.x) == &f.win);
    // A grab of the keyboard and its end: the window stays active.
    try focus(&f, 10, 1);
    try focus(&f, 9, 2);
    try f.poll(&out);
    try std.testing.expectEqualStrings("", try wire.heard(&heard));
    // The focus and a text go to the bridge through the entries of the backend.
    f.x.platform().accessFocus(&f.win, 0x31);
    f.x.platform().announce(&f.win, "Saved", .polite);
    try std.testing.expectEqualStrings("0_31 StateChanged focused 1 0\n0_31 Focus  0 0\n0_30 Announcement  1 Saved\n", try wire.heard(&heard));
    try focus(&f, 10, 0);
    try f.poll(&out);
    try std.testing.expectEqualStrings("0_30 Deactivate  0 0\n0_30 StateChanged active 0 0\n", try wire.heard(&heard));
    try std.testing.expect(X11.a11yActive(f.x) == null);
}
