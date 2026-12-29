//! The widget tree. A widget is one node with a path, a class, a parent,
//! and children in stacking order. A class is a table of functions.
//! `create` checks the path, makes the node, and registers its command.
//!
//! The life of a widget has three states, and each state only moves forward:
//!
//! - `alive`: the widget is in the path table and takes part in events.
//! - `destroying`: `destroy` started. The widget gets no event except its
//!   own Destroy event, no subsystem holds it, and it gets no new child.
//! - `dead`: the widget left the tree, the table, and the interpreter.
//!   The memory stays on the dead list of the App.
//!
//! `destroy` ends for each tree. A new child needs an alive parent, so
//! the count of alive children of a destroying widget only goes down. A
//! child that is still destroying in an outer call loses its parent link.
//! The App frees the dead list only when `App.enter` has no open call, so
//! a pointer that Zig code holds across a script stays valid memory.
//!
//! The `ctx` of a widget command is a `Handle`. The interpreter can keep a
//! command after its widget is freed: a `namespace import` adds a second
//! key, and an execution trace runs a script before the command. The
//! handle has a nullable widget, and the command loses its `ctx`, so each
//! such call finds null and gives `invalid command name`. The memory of a
//! handle lives until `App.deinit`, and a later widget takes it again.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const app_mod = @import("app.zig");
const options = @import("options.zig");
const style_mod = @import("style.zig");
const layout = @import("layout.zig");
const scene = @import("scene.zig");
const bind = @import("bind.zig");
const focus = @import("focus.zig");
const anim = @import("anim.zig");
const App = app_mod.App;

pub const State = packed struct(u16) {
    hover: bool = false,
    pressed: bool = false,
    focus: bool = false,
    disabled: bool = false,
    selected: bool = false,
    readonly: bool = false,
    invalid: bool = false,
    alternate: bool = false,
    background: bool = false,
    /// A scroll moved the view a moment ago (`:scrolling`).
    scrolling: bool = false,
    /// An entry shows its placeholder text (`:placeholder-shown`).
    placeholder: bool = false,
    /// A button with `-default active` (`:default`).
    default_button: bool = false,
    /// A `ttk` widget has the state `active` that a script set, and no `hover`.
    active_only: bool = false,
    /// The widget has the focus and shows it (`:focus-visible`): the focus
    /// came from the keyboard, or the widget takes typed text (`focus.zig`).
    focus_visible: bool = false,
    _pad: u2 = 0,
};

pub const Dirty = packed struct(u8) {
    style: bool = true,
    measure: bool = true,
    layout: bool = true,
    paint: bool = true,
    /// The style is stale because the stylesheets changed: a sheet was
    /// added or removed, or the scheme, the accent, or the scale of the
    /// system changed. The new style shows at once, with no transition.
    sheet: bool = false,
    /// The change moves a view and no content: a widget that keeps its
    /// paint for a scroll (the canvas) keeps it.
    scroll: bool = false,
    _pad: u2 = 0,

    pub const none: Dirty = .{ .style = false, .measure = false, .layout = false, .paint = false };

    pub fn merge(a: Dirty, b: Dirty) Dirty {
        return @bitCast(@as(u8, @bitCast(a)) | @as(u8, @bitCast(b)));
    }

    pub fn any(a: Dirty) bool {
        return @as(u8, @bitCast(a)) != 0;
    }
};

pub const Life = enum { alive, destroying, dead };

/// The `ctx` of a widget command. See the top of this file.
pub const Handle = struct {
    widget: ?*Widget,
    /// The command of the widget, or null once a script deleted it. The
    /// C ABI reads its traces, so that a call from the handle needs no
    /// lookup of the command (abi.zig `runWidgetText`).
    command: ?*ztcl.interp.Command = null,
    /// The next handle of the App, for `App.deinit`.
    next: ?*Handle,
    /// The next handle that no command has, for the next widget.
    spare: ?*Handle = null,
};

/// A widget whose width changes again within `layout.hold_us` keeps its
/// widest width until the changes stop (`layout.holdWidth`).
pub const Hold = struct {
    /// The time of the last change of the measured width.
    last_us: ?i64 = null,
    /// The width that the geometry managers give the widget while the
    /// hold lasts, 0 for no hold. `req` keeps the measured width, so
    /// `winfo reqwidth` gives it as in Tk.
    w: i32 = 0,
    /// The timer that measures the widget again when the hold ends.
    timer: ?u64 = null,
};

/// The width that a geometry manager reads for a widget: its requested
/// width, or the wider width of a hold (`layout.holdWidth`).
pub fn layoutWidth(w: *const Widget) i32 {
    return @max(w.req.w, w.hold.w);
}

/// A widget that a geometry manager moved paints at an offset from its
/// place that goes to 0 (`layout.startSlide`).
pub const Slide = struct {
    /// The offset at the start, in logical pixels.
    dx: f32,
    dy: f32,
    start_us: i64,
};

/// The visuals of the headless screen, as on an Xvfb screen of 24 bits.
/// The visual of a window: the TrueColor and DirectColor visuals of 24
/// bits, and the TrueColor visual of 32 bits with alpha, as an X server
/// with an ARGB visual has (visual-9.1 of Tk 9.1).
pub const Visual = enum(u2) { inherit, true_color, direct_color, true_color_32 };

/// The next id of `winfo id`. Each widget of the process gets its own
/// id, so two live widgets never share one, in one app or in two apps of
/// a hub (#2316). Ids start at 0x100000, the form of an X window id.
var next_window_id: std.atomic.Value(u32) = .init(0x100000);

/// The id of `winfo id` and of `-use` of a widget.
pub fn windowId(w: *const Widget) u32 {
    return w.window_id;
}

/// The key of one image element of a ttk layout at its last draw: the
/// image, the size, and the content of the image and of the nodes below.
pub const NodeKey = struct { look: u64 = 0, content: u64 = 0 };

pub const Widget = struct {
    app: *App,
    /// Owned by the App allocator, for example ".f.ok".
    path: []const u8,
    class: *const Class,
    tk_class: []const u8,
    parent: ?*Widget,
    children: std.ArrayListUnmanaged(*Widget) = .empty,
    /// The order of creation in the app. `raise` and `lower` change the
    /// order of `children` and keep this one. A container with
    /// `display: flex` orders its items by it, as CSS orders the items
    /// by the order of the document (#944).
    serial: u64 = 0,
    /// The id of `winfo id`, unique in the process (`windowId`).
    window_id: u32 = 0,
    /// Position in the parent, and size.
    geom: geom.Rect = .{},
    /// Requested size.
    req: geom.Size = .{},
    mapped: bool = false,
    /// The widget has a window, as in Tk: from its first map, or from
    /// `winfo id`. `event generate` drops an event for a widget with no
    /// window (#1105).
    has_window: bool = false,
    /// A geometry manager has set the geometry once (`layout.setGeom`).
    laid: bool = false,
    /// Pack or grid took the last content of this container away: it
    /// keeps its requested size until it gets content again or a
    /// configure, as in Tk, where Unlink of tkPack.c and tkGrid.c makes
    /// no new request.
    keep_req: bool = false,
    /// The size of the widget itself at its last measure, with no content
    /// (`Class.measure`).
    own: geom.Size = .{},
    /// The widget is new, or a configure ran after its last measure: the
    /// next measure requests its own size, as Tk requests it in the
    /// configure.
    own_due: bool = true,
    /// The script changed `-text` after the widget was shown: the style
    /// gives its digits one width (`style.autoNumeric`).
    text_changed: bool = false,
    /// The hold of the width of the widget (`layout.holdWidth`).
    hold: Hold = .{},
    /// A widget of a dialog of ztk that no script reaches (capask.zig):
    /// `App.find` and `App.lookup` do not give it, it has no command, and
    /// it runs no binding.
    sealed: bool = false,
    /// The move of the widget to its new place (`layout.slideOffset`).
    slide: ?Slide = null,
    /// The place of the widget in the last paint, and the frame of its
    /// window (`frames`) of that paint.
    painted: ?struct { x: i32, y: i32, frame: u32 } = null,
    /// For a toplevel: the count of its frames that painted.
    frames: u32 = 0,
    /// For a toplevel: the images that its last frame left out, as the
    /// image page had no room (`Atlas.images_dropped`).
    images_dropped: u32 = 0,
    /// The images that the last paint of a toplevel showed with less detail
    /// (`Atlas.images_reduced`).
    images_reduced: u32 = 0,
    /// A toplevel: `update geometry` painted it and showed no picture.
    /// The next frame with a picture paints and shows it. A second
    /// `update geometry` with no change between has nothing to do.
    picture_owed: bool = false,
    state: State = .{},
    /// The states `user1` to `user6` of a `ttk` widget, `user6` in the low bit.
    ttk_user: u8 = 0,
    /// The visual of `-visual` of a frame or a toplevel: inherit (the
    /// visual of the parent), the TrueColor visual of the screen, or the
    /// DirectColor visual (`winfo visualsavailable`).
    visual: Visual = .inherit,
    dirty: Dirty = .{},
    /// The keys of the image elements of a ttk layout of the script at
    /// their last draw (`ttk/style.zig` `paintElements`), owned.
    node_keys: []NodeKey = &.{},
    /// An Expose event came since the last paint: a node whose image
    /// changed draws again (`paintElements`).
    exposed: bool = false,
    /// Counts up at each change of the content of the widget: each
    /// `invalidate` that is not a scroll (`Dirty.scroll`).
    content_serial: u32 = 0,
    /// Counts up at each `invalidate`, a scroll too: the key of the
    /// picture of the widget (`App.paintRecorded`).
    paint_serial: u32 = 0,
    /// The picture of the last paint of the widget, when the app paints
    /// through pictures (`App.record`, docs/dev/widget-recording.md).
    picture: ?*@import("record.zig").WidgetPicture = null,
    /// The state of the life of the widget. See the top of this file.
    life: Life = .alive,
    /// The answers of `winfo` that the first step of `destroy` takes away.
    /// A `<Destroy>` binding still gets them, as in Tk.
    last: struct { manager: []const u8 = "", mapped: bool = false, viewable: bool = false } = .{},
    /// The `ctx` of the command of the widget.
    handle: ?*Handle = null,
    /// The next widget on the dead list. The list needs no allocation, so a delete cannot fail.
    next_dead: ?*Widget = null,
    /// The data of the class.
    data: ?*anyopaque = null,
    /// The texts for a screen reader, from `ztk::accessible`,
    /// `tk accessible`, or the Zig API: null until the first set, so a
    /// widget with none costs one pointer.
    a11y: ?*@import("a11y.zig").Texts = null,
    /// One slot for each option spec of the class.
    opts: []options.Slot = &.{},
    /// The color scheme of a toplevel that has one of its own: true is
    /// dark (`ztk::style scheme PATH dark`). Null follows the parent.
    own_dark: ?bool = null,
    /// True after the first style was computed. A new widget does not animate.
    styled: bool = false,
    /// Which rules of the sheets reach the widgets inside this one
    /// (`StyleSet.reach`), at the last style.
    reach: u64 = 0,
    /// The computed style. Valid when `dirty.style` is false.
    style: style_mod.Style = .{},
    /// The style classes.
    classes: std.ArrayListUnmanaged([]const u8) = .empty,
    /// The class `segmented` of a row of radiobuttons (`segments.zig`):
    /// `segment_auto` is true when the row check added it, and
    /// `segment_off` is true after `ztk::class PATH remove segmented`.
    segment_auto: bool = false,
    segment_off: bool = false,
    /// Scratch of the row check: true while the widget is in a row.
    segment_mark: bool = false,
    /// The geometry manager of this widget, and its data (for grid: `*grid.Cell`).
    manager: ?*const layout.Manager = null,
    /// Set by `wm manage` and `wm forget` (wm.zig): true for a frame or a
    /// labelframe with a window of its own, false for a toplevel without
    /// one. Null keeps the kind of the class.
    wm_top: ?bool = null,
    manager_data: ?*anyopaque = null,
    /// The manager that places the content of this widget, and its data.
    container_manager: ?*const layout.Manager = null,
    container_data: ?*anyopaque = null,
    /// A second manager of the content and its data: pack and grid share
    /// a container while one of them does not propagate (layout.claim).
    shared_manager: ?*const layout.Manager = null,
    shared_data: ?*anyopaque = null,
    /// The data of `pack` for this widget (`*pack.Entry`), and of `place` (`*place.Entry`).
    pack_data: ?*anyopaque = null,
    /// The data of `flex` for this widget (`*flex.Entry`).
    flex_data: ?*anyopaque = null,
    /// True after a forget command of a manager (`pack forget`, `grid
    /// forget`, `place forget`, `flex forget`, or the forget of a paned
    /// window): a container with `display: flex` does not take the widget
    /// as an item, as in Tk, where such a widget stays unmapped. A manager
    /// that takes the widget again clears it (ztk#1501).
    forgotten: bool = false,
    place_data: ?*anyopaque = null,
    /// The widgets that `place` puts in this widget, oldest first.
    placed: std.ArrayListUnmanaged(*Widget) = .empty,
    /// The tags of the widget for `bind`, or null for the default tags. Owned.
    bindtags: ?[][]u8 = null,
    /// The geometry and the mapped flag that the last Configure, Map, or Unmap event reported.
    cfg_geom: geom.Rect = .{},
    cfg_mapped: bool = false,
    /// True after the program hid the widget or a container of it: its next
    /// Map event starts from its `@starting-style` once more.
    starts_again: bool = false,
    /// True after a scroll command of the widget failed: the next report
    /// of its view runs the command again with the same fractions, as
    /// `wish` does, so a scrollbar made after the error catches up.
    scroll_retry: bool = false,

    /// The `-style` of a `ttk` widget, or empty.
    pub fn ttkStyle(w: *const Widget) []const u8 {
        if (!w.class.ttk) return "";
        const s = options.maybe(w, "-style") orelse return "";
        return if (s.set) s.text else "";
    }

    /// The type of the widget for a selector: the last part of its `ttk`
    /// style (`Accent.TButton` gives `TButton`), else its Tk class.
    pub fn styleType(w: *const Widget) []const u8 {
        const st = w.ttkStyle();
        if (st.len == 0) return w.tk_class;
        const i = std.mem.lastIndexOfScalar(u8, st, '.');
        const t = if (i) |k| st[k + 1 ..] else st;
        // The styles of a toggleswitch for its sizes (`Toggleswitch2`,
        // `ToggleswitchEx3`) have the type `Toggleswitch`.
        if (std.mem.eql(u8, w.tk_class, "Toggleswitch") and std.mem.startsWith(u8, t, "Toggleswitch")) return "Toggleswitch";
        return t;
    }

    /// True when the widget has a style class. The parts of a `ttk`
    /// style before its type count as classes, with no case, so
    /// `Switch.TCheckbutton` has the class `switch`.
    pub fn hasClass(w: *const Widget, cls: []const u8) bool {
        for (w.classes.items) |c| if (std.mem.eql(u8, c, cls)) return true;
        if (w.class.option_class) |f| if (std.mem.eql(u8, f(w), cls)) return true;
        const st = w.ttkStyle();
        const end = std.mem.lastIndexOfScalar(u8, st, '.') orelse return false;
        var parts = std.mem.splitScalar(u8, st[0..end], '.');
        while (parts.next()) |p| if (std.ascii.eqlIgnoreCase(p, cls)) return true;
        return false;
    }

    pub fn alive(w: *const Widget) bool {
        return w.life == .alive;
    }

    /// True for a widget that is alive and has its data. A script can
    /// destroy a widget, and `wm forget` drops the data of a frame. Code
    /// that ran a script tests this first, and then gets the data again.
    /// A class with no data needs `alive`.
    pub fn live(w: *const Widget) bool {
        return w.life == .alive and w.data != null;
    }

    /// The last part of the path.
    pub fn name(w: *const Widget) []const u8 {
        if (w.parent == null) return "";
        const i = std.mem.lastIndexOfScalar(u8, w.path, '.').?;
        return w.path[i + 1 ..];
    }

    /// The path of the toplevel of the widget.
    pub fn toplevelPath(w: *const Widget) []const u8 {
        var x = w;
        while (!x.isToplevel()) x = x.parent orelse return x.path;
        return x.path;
    }

    /// Sets the tags for `bind`. An empty list gives the default tags back.
    pub fn setBindtags(w: *Widget, parts: []const ztcl.Value, it: *ztcl.Interp) !void {
        const gpa = w.app.gpa;
        w.freeBindtags();
        if (parts.len == 0) return;
        const list = try gpa.alloc([]u8, parts.len);
        var n: usize = 0;
        errdefer {
            for (list[0..n]) |t| gpa.free(t);
            gpa.free(list);
        }
        for (parts) |p| {
            list[n] = try gpa.dupe(u8, try it.str(p));
            n += 1;
        }
        w.bindtags = list;
    }

    fn freeBindtags(w: *Widget) void {
        const gpa = w.app.gpa;
        if (w.bindtags) |list| {
            for (list) |t| gpa.free(t);
            gpa.free(list);
            w.bindtags = null;
        }
    }

    pub fn toplevel(w: *Widget) *Widget {
        var x = w;
        while (!x.isToplevel()) x = x.parent orelse return x;
        return x;
    }

    /// True when the widget shows the dark scheme: the scheme of its
    /// nearest window with one of its own, else the scheme of the app.
    pub fn dark(w: *const Widget) bool {
        return w.schemeOr(w.app.env.dark);
    }

    /// As `dark`, with `base` in place of the scheme of the app.
    pub fn schemeOr(w: *const Widget, base: bool) bool {
        var x: ?*const Widget = w;
        while (x) |v| : (x = v.parent) if (v.own_dark) |d| return d;
        return base;
    }

    pub fn isToplevel(w: *const Widget) bool {
        return w.wm_top orelse w.class.is_toplevel;
    }

    pub fn afterConfigure(w: *Widget, changed: []const usize) ztcl.Error!void {
        w.own_due = true;
        if (w.class.configured) |f| try f(w, changed);
    }

    /// Sets flags on this widget and the flags that follow from them. A
    /// new size request changes the layout of each ancestor. Each change
    /// paints the toplevel again.
    pub fn invalidate(w: *Widget, d: Dirty) void {
        if (w.app.dbg.trace.mask != 0) @import("debug.zig").dirty(w, d);
        w.dirty = w.dirty.merge(d);
        if (!d.scroll) w.content_serial +%= 1;
        w.paint_serial +%= 1;
        // The App keeps a style flag, so a frame with no change can return at once.
        if (d.style) w.app.style_pending = true;
        if (d.measure) {
            var p = w.parent;
            while (p) |x| : (p = x.parent) x.dirty.measure = true;
            // A container that is not the parent, such as a panedwindow or
            // the window of `pack -in`, asks for a new size too.
            if (w.manager) |m| if (m.container_of) |f| if (f(w)) |c| if (c != w.parent) {
                var q: ?*Widget = c;
                while (q) |x| : (q = x.parent) x.dirty.measure = true;
            };
        }
        w.toplevel().dirty.paint = true;
        w.app.requestFrame();
    }
};

pub const Class = struct {
    /// "frame"
    command: []const u8,
    /// "Frame"
    tk_class: []const u8,
    is_toplevel: bool = false,
    /// True for a class whose widgets have no bind tag of their toplevel (the menu).
    no_toplevel_tag: bool = false,
    /// True for a class whose children scroll with its content, such as the
    /// window items of a canvas: each child stays inside the box of the
    /// widget, with its focus outline and its shadow (`App.paintNode`).
    clips_children: bool = false,
    /// How far the shadow or the outline of a part (the slider of a scale)
    /// reaches out of the box of the widget, in logical pixels. The paint
    /// clip of the widget takes it (`paint.reach`).
    part_overflow: ?*const fn (w: *Widget) i32 = null,
    focusable: bool = false,
    /// True while a widget that is no text widget takes typed text, such
    /// as a web view with a field of its page in focus: the input method
    /// and the soft keyboard turn on for it (`textinput.sync`), with no
    /// text, caret, or selection of the widget.
    wants_text: ?*const fn (w: *const Widget) bool = null,
    /// True for a class of the older option table of Tk (the canvas):
    /// `configure` gives a synonym as its name and the database name of
    /// its target, {-bd borderWidth}, and the others {-bd -borderwidth}.
    synonym_db_name: bool = false,
    init: ?*const fn (w: *Widget) anyerror!void = null,
    deinit: ?*const fn (w: *Widget) void = null,
    specs: []const options.Spec = &.{},
    /// The requested size from the content, the style, and the options.
    measure: ?*const fn (w: *Widget) geom.Size = null,
    /// The least size that the widget requests, whatever its geometry
    /// manager asks for. A labelframe needs room for its title.
    req_floor: ?*const fn (w: *Widget) geom.Size = null,
    /// Adds the quads of the widget. The origin of the builder is the
    /// top-left corner of the widget.
    paint: ?*const fn (w: *Widget, b: *scene.Builder) anyerror!void = null,
    /// False for a class whose paint reads a state that `invalidate` does
    /// not cover, such as the time: it paints each frame with no picture.
    record: bool = true,
    /// A part of the key of the picture of the widget for a paint that
    /// reads a state of another widget, such as the places of its
    /// neighbors: a new value paints the widget again.
    paint_key: ?*const fn (w: *const Widget) u64 = null,
    /// Removes what the class holds in the interpreter and the loop: its
    /// variable traces and its timers. `destroy` calls it one time.
    teardown: ?*const fn (w: *Widget) void = null,
    /// Adds the variable traces of the widget again. `App.maybeCompact` calls it,
    /// because a compact of the interpreter drops the variable traces.
    retrace: ?*const fn (w: *Widget) void = null,
    /// The command word of the variable trace of the class.
    trace_command: []const u8 = "",
    /// The name of the variable that the widget traces, or empty.
    traced_var: ?*const fn (w: *const Widget) []const u8 = null,
    /// A second traced variable (for example `-variable` beside `-textvariable`) and its command word.
    traced_var2: ?*const fn (w: *const Widget) []const u8 = null,
    trace_command2: []const u8 = "",
    /// Space that the class adds inside the border and the padding, for
    /// example the title of a labelframe. The geometry managers keep their
    /// content out of it.
    extra_insets: ?*const fn (w: *Widget) geom.Insets = null,
    /// Places the widgets that the class manages beside the manager of its
    /// content, for example the `-labelwidget` of a labelframe. The layout
    /// pass calls it after the manager of the content.
    arrange_extra: ?*const fn (w: *Widget) void = null,
    /// The accessibility role of the class (section 4.9 of the plan).
    role: []const u8 = "",
    /// Fills the value, the states, and the items that a screen reader
    /// reads, in memory of the allocator (`a11y.zig`).
    access: ?*const fn (w: *Widget, a: std.mem.Allocator, d: *@import("a11y.zig").Detail) anyerror!void = null,
    /// True for a `ttk` class: it has `-style`, `state`, and `instate`.
    ttk: bool = false,
    /// A second type that the selectors of the class match: the classic
    /// class of a `ttk` class (`Button` for `TButton`).
    css_base: []const u8 = "",
    /// A style class that comes from an option, such as the `-tone` of a
    /// badge: a selector `Badge.warning` matches it. Null for no class.
    option_class: ?*const fn (w: *const Widget) []const u8 = null,
    /// The value of `-text` while a `-textvariable` supplies it, or null.
    variable_text: ?*const fn (w: *const Widget) ?[]const u8 = null,
    /// Runs one time after the options of the create command, also when it has none.
    created: ?*const fn (w: *Widget) ztcl.Error!void = null,
    /// Runs after `apply` changed options. `changed` has the spec indexes.
    configured: ?*const fn (w: *Widget, changed: []const usize) ztcl.Error!void = null,
    /// The value that `cget` gives for an option, when it differs from
    /// the stored text; null gives the stored text.
    cget_value: ?*const fn (w: *Widget, name: []const u8) ?ztcl.Value = null,
    /// True: `subcommand` has `configure` and `cget` too, with options of
    /// its own (the test command `testobjconfig`, widgets/testobj.zig).
    own_options: bool = false,
    /// A widget subcommand other than `configure` and `cget`. It returns
    /// null when the class does not have the subcommand.
    subcommand: ?*const fn (w: *Widget, it: *ztcl.Interp, argv: []const ztcl.Value) ztcl.Error!?ztcl.Value = null,
    /// The names of the subcommands that `subcommand` has, in order, for the error message.
    extra_subcommands: []const []const u8 = &.{},
    /// Runs after each restyle of the widget, for a size that a ttk style
    /// lookup gives and the computed style does not hold.
    restyled: ?*const fn (*Widget) void = null,
    /// The complete list of subcommand names for the error message. It replaces `extra_subcommands`.
    bad_option_list: []const u8 = "",
    /// The list of Tcl 9 mode, when Tk 9 has other subcommands.
    bad_option_list9: []const u8 = "",
    /// The options of `configure` in the order of wish 9.1, when it differs
    /// from the order of the specs (the ttk widgets of Tk 9.1). The options
    /// that it does not name follow in the order of the specs.
    order9: []const []const u8 = &.{},
    /// Runs for each event of the widget before its bindings: the items of a canvas.
    event: ?*const fn (w: *Widget, ev: *const bind.WidgetEvent) void = null,
    /// The pointer shape of a part under the pointer, such as a sash, or
    /// null. It comes before the `-cursor` option.
    cursor: ?*const fn (w: *const Widget) ?@import("platform/platform.zig").Cursor = null,
    /// Adds quads over the children of the widget, after their paint.
    overlay: ?*const fn (w: *Widget, b: *scene.Builder) anyerror!void = null,
    /// The views that a finger on the point `x`, `y` of the widget drags,
    /// with their sizes up to date, or null when the widget has none now.
    pan: ?*const fn (w: *Widget, x: i32, y: i32) ?@import("scroll.zig").Pan = null,
    /// True when `script`, the class binding of `<MouseWheel>` or of
    /// `<TouchpadScroll>`, does nothing for the widget now, so a
    /// container with `overflow` around the widget takes the wheel (`flex.zig`). False for a script of the app.
    idle_wheel: ?*const fn (w: *Widget, script: []const u8) bool = null,
    /// The boxes of the items that a drag takes at the point `x`, `y` of
    /// the widget, for the drag picture (`dragimage.zig`), or null for a
    /// picture of the whole widget.
    drag_items: ?@import("dragimage.zig").Hook = null,
    /// The insert line of a drop at the point `x`, `y` of the widget, while
    /// an in-app drag is over it as a target (`dropline.zig`), or null.
    drop_line: ?@import("dropline.zig").Hook = null,
};

/// The name of a variable in the global namespace, as `-textvariable` reads it.
/// The caller frees the result.
pub fn globalVar(gpa: std.mem.Allocator, name: []const u8) ![]u8 {
    if (std.mem.startsWith(u8, name, "::")) return gpa.dupe(u8, name);
    return std.fmt.allocPrint(gpa, "::{s}", .{name});
}

/// The text of a trace script: the command and the path of the widget as one list element.
pub fn traceScript(a: std.mem.Allocator, command: []const u8, path: []const u8) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    out.appendSlice(a, command) catch return "";
    out.append(a, ' ') catch return "";
    ztcl.value.appendElement(a, &out, path, false) catch return "";
    return out.items;
}

/// Makes a widget of `class` at `path` with the option pairs `pairs`, as
/// the class command does: the values of the option database, then the
/// pairs, then the hook `created` of the class. The class command and the
/// native API (src/api/) both make widgets here. Call it between
/// `app.enter` and `app.leave`.
pub fn make(app: *App, class: *const Class, path: []const u8, pairs: []const ztcl.Value) ztcl.Error!*Widget {
    const it = app.it;
    const w = try create(app, class, path);
    // The option database gives the values that the script does
    // not give. A bad value of the database is left out, except in a class
    // with the option table of Tk.
    if (app.option_db.entries.items.len > 0) {
        const a = it.alloc();
        app.dbg.from_db = true;
        defer app.dbg.from_db = false;
        // The class of the window picks the entries of the database, so a
        // `-class` of the command or of the database goes first. As the
        // pre-scan of TkCreateFrame (generic/tkFrame.c, tag core-8-6-16),
        // an abbreviation of at least `-cl` counts. A bad pair fails again
        // in the apply of all pairs below, which reports the error.
        // The last `-class` wins, as in the pre-scan of Tk. A name that is
        // not a string cannot be `-class`.
        var found: ?usize = null;
        var k: usize = 0;
        while (k + 1 < pairs.len) : (k += 2) {
            const arg = it.str(pairs[k]) catch continue;
            if (arg.len >= 3 and std.mem.startsWith(u8, "-class", arg)) found = k;
        }
        if (found) |f| {
            options.applyEx(w, it, pairs[f .. f + 2], true) catch {};
        } else for (class.specs) |sp| {
            if (!std.mem.eql(u8, sp.name, "-class") or sp.db_name.len == 0) continue;
            const v = @import("optiondb.zig").lookup(app, w, sp.db_name, sp.db_class, a) orelse continue;
            const pair = [_]ztcl.Value{ .{ .str = sp.name }, .{ .str = v } };
            options.applyEx(w, it, &pair, true) catch {};
        }
        for (class.specs) |sp| {
            // An option that the script cannot name, such as the colors of
            // a ttk::button, takes no value of the database (ztk#2517).
            if (sp.type == .synonym or sp.db_name.len == 0 or options.hiddenIn(sp, it)) continue;
            if (std.mem.eql(u8, sp.name, "-class")) continue;
            const v = @import("optiondb.zig").lookup(app, w, sp.db_name, sp.db_class, a) orelse continue;
            const pair = [_]ztcl.Value{ .{ .str = sp.name }, .{ .str = v } };
            options.applyEx(w, it, &pair, true) catch |e| {
                // A bad value of a `ttk` widget fails its construction:
                // TtkWidgetConstructorObjCmd (ttkWidget.c) gives up when Tk_InitOptions
                // or the configure of the option database values fails.
                if (class.ttk) {
                    destroy(w);
                    return e;
                }
                // A class with the option table of Tk fails on a bad value.
                if (e != error.TclError or !options.optionTable(w)) continue;
                it.startContext("\n    (database entry for \"{s}\" in widget \"{s}\")", .{ sp.name, w.path });
                destroy(w);
                return e;
            };
        }
    }
    options.applyEx(w, it, pairs, true) catch |e| {
        destroy(w);
        return e;
    };
    if (class.created) |f| f(w) catch |e| {
        destroy(w);
        return e;
    };
    if (!w.alive()) {
        // TtkWidgetConstructorObjCmd (ttkWidget.c) checks the widget after its configure.
        if (class.ttk) return it.fail("widget has been destroyed", .{});
        return it.fail("can't create window: it was deleted", .{});
    }
    return w;
}

/// The command that makes a widget of one class. The class is bound at
/// compile time, so an enter trace that renames or replaces the command
/// cannot change it.
fn isFrameCommand(name: []const u8) bool {
    return std.mem.eql(u8, name, "frame") or std.mem.eql(u8, name, "toplevel") or std.mem.eql(u8, name, "labelframe");
}

pub fn classCommand(comptime class: *const Class) ztcl.interp.NativeFn {
    return struct {
        fn call(it: *ztcl.Interp, argv: []const ztcl.Value, site: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
            const app = App.of(it);
            app.enter();
            defer app.leave();
            if (app.dbg.sources) app.dbg.site = site;
            if (argv.len < 2) return it.wrongArgs(class.command ++ " pathName ?-option value ...?");
            // Tk 9 checks the count of the words of a frame first
            // (TkCreateFrame of generic/tkFrame.c at core-9-1-0), and of
            // a ttk widget (ttk::label-1.4 of ttk.test of Tk 9.1).
            if (argv.len % 2 != 0 and it.tcl9() and comptime (isFrameCommand(class.command) or std.mem.startsWith(u8, class.command, "ttk::")))
                return it.wrongArgs(class.command ++ " pathName ?-option value ...?");
            const w = try make(app, class, try it.str(argv[1]), argv[2..]);
            const pathcopy = try it.alloc().dupe(u8, w.path);
            return .{ .str = pathcopy };
        }
    }.call;
}

/// True when the command of the widget path is not the command of ztk:
/// an app renamed it and put a procedure in its place, as ctext does.
/// The class bindings then edit through that procedure, as the bindings
/// of Tk do.
pub fn commandWrapped(w: *const Widget) bool {
    const c = w.app.it.findCommand(w.path) orelse return false;
    return !isWidgetCommand(c);
}

/// True when the command `name` is the command of the main window `.`,
/// also after a `rename`.
pub fn isMainWindowCommand(it: *ztcl.Interp, name: []const u8) bool {
    const c = it.findCommand(name) orelse return false;
    if (!isWidgetCommand(c)) return false;
    const h: *Handle = @ptrCast(@alignCast(c.ctx orelse return false));
    const w = h.widget orelse return false;
    return std.mem.eql(u8, w.path, ".");
}

/// True for a command that runs `widgetCommand`, also under an execution trace.
fn isWidgetCommand(c: *const ztcl.interp.Command) bool {
    if (c.impl == .native and c.impl.native == widgetCommand) return true;
    const t = c.traces orelse return false;
    const orig = t.orig orelse return false;
    return orig == .native and orig.native == widgetCommand;
}

/// The widget of the command that runs, or null when it is gone. The name
/// is looked up again, because an enter trace can delete or replace the
/// widget, and can run the same call site with another name.
fn commandWidget(it: *ztcl.Interp, argv: []const ztcl.Value, cmd: ?*ztcl.interp.Cmd) ztcl.Error!?*Widget {
    const c: ?*ztcl.interp.Command = it.findCommand(try it.str(argv[0])) orelse if (cmd) |site| site.resolved else null;
    const found = c orelse return null;
    if (!isWidgetCommand(found)) return null;
    const h: *Handle = @ptrCast(@alignCast(found.ctx orelse return null));
    // A sealed widget has no command for a script (capask.zig).
    if (h.widget) |w| if (w.sealed) return null;
    return h.widget;
}

/// A copy of `v` in the arena of the interpreter. A subcommand can give
/// a string that the widget owns, for example the text of a tree item,
/// and the widget frees that string at a later change or delete. A
/// variable that holds the result keeps the copy.
fn own(it: *ztcl.Interp, v: ztcl.Value) ztcl.Error!ztcl.Value {
    const a = it.alloc();
    // A command value of an option is in the arena already. A copy of it
    // is a plain string with no command (ztk#2247).
    if (it.holdsCommandValue(v)) return v;
    switch (v) {
        .str => |s| return .{ .str = try a.dupe(u8, s) },
        .list => |l| {
            const src = l.items();
            const out = try a.alloc(ztcl.Value, src.len);
            for (src, out) |x, *o| o.* = try own(it, x);
            const copy = try ztcl.value.newList(a, out);
            // A list with a text of its own, such as `#all`, keeps it
            // (`kinds.withText`).
            if (l.obj.str_for == l.len and l.obj.own_stamp == 0) {
                copy.list.obj.str = try a.dupe(u8, l.obj.str);
                copy.list.obj.str_for = l.len;
            }
            return copy;
        },
        else => return v,
    }
}

/// The widget command: `.f option ?arg ...?`. The `ctx` of the command is a `Handle`.
pub fn widgetCommand(it: *ztcl.Interp, argv: []const ztcl.Value, cmd: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const w = (try commandWidget(it, argv, cmd)) orelse {
        const name = try it.str(argv[0]);
        return options.failCode(it, "TCL LOOKUP COMMAND", name, "invalid command name \"{s}\"", .{name});
    };
    if (w.class.ttk and it.tcl9() and argv.len >= 2 and std.mem.eql(u8, try it.str(argv[1]), "style")) return ttkStyleName(w, it, argv);
    return runOn(w, it, argv, cmd);
}

/// `path style` of a ttk widget in Tk 9: the style that the widget uses,
/// `-style` or else its class. A scale, a progressbar, and a scrollbar
/// put `Horizontal.` or `Vertical.` of `-orient` before it, as
/// ttk_widget.n and the tests of Tk 9.1 show.
fn ttkStyleName(w: *Widget, it: *ztcl.Interp, argv: []const ztcl.Value) ztcl.Error!ztcl.Value {
    // Tk 9.1 gives the usage of an empty list of arguments: a space at the end.
    if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} style \"", .{w.path});
    const set = if (options.maybe(w, "-style")) |o| o.text else "";
    const base = if (set.len > 0) set else w.tk_class;
    const oriented = for ([_][]const u8{ "TScale", "TProgressbar", "TScrollbar" }) |n| {
        if (std.mem.eql(u8, w.class.tk_class, n)) break true;
    } else false;
    if (!oriented) return .{ .str = try it.alloc().dupe(u8, base) };
    // `-orient` is a word: 0 is horizontal.
    const horizontal = if (options.maybe(w, "-orient")) |o| o.value == .word and o.value.word == 0 else false;
    const pre = if (horizontal) "Horizontal." else "Vertical.";
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "{s}{s}", .{ pre, base }) };
}

/// Runs the widget command of `w` with the words `argv`, whose first word
/// is the path: `widgetCommand` after the lookup of the widget. The C ABI
/// calls it with the widget of a handle, with no lookup of the command.
pub fn runOn(w: *Widget, it: *ztcl.Interp, argv: []const ztcl.Value, cmd: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const app = w.app;
    app.enter();
    defer app.leave();
    if (argv.len < 2) {
        // The classic panedwindow of Tk 8.6 says ?arg arg...? (tkPanedWindow.c).
        if (!it.tcl9() and std.mem.eql(u8, w.class.tk_class, "Panedwindow"))
            return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} option ?arg arg...?\"", .{w.path});
        return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} option ?arg ...?\"", .{w.path});
    }
    const sub = try it.str(argv[1]);
    // A start of `configure` or `cget` names it when no other subcommand
    // starts with it: `.t co` is ambiguous with `compare` and `count`.
    // The names are read only for a word that starts one of the two.
    const starts = std.mem.startsWith(u8, "configure", sub) or std.mem.startsWith(u8, "cget", sub);
    const short_ok = starts and !w.class.own_options and sub.len >= 2 and (std.mem.eql(u8, sub, "configure") or std.mem.eql(u8, sub, "cget") or !(try startsMany(w, it, sub)));
    if (short_ok and std.mem.startsWith(u8, "configure", sub)) {
        if (app.dbg.sources) app.dbg.site = cmd;
        return own(it, try options.configure(w, it, argv[2..]));
    }
    if (short_ok and std.mem.startsWith(u8, "cget", sub)) {
        if (argv.len != 3) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} cget option\"", .{w.path});
        return own(it, try options.cget(w, it, argv[2]));
    }
    if (w.class.subcommand) |f| {
        if (try f(w, it, argv)) |v| return own(it, v);
        // A unique start of a subcommand names it, as in Tk: `.t comp`
        // is `.t compare`.
        if (w.alive()) if (try expandSub(w, it, sub)) |full| {
            const words = try it.alloc().dupe(ztcl.Value, argv);
            words[1] = .{ .str = full };
            if (!w.class.own_options and std.mem.eql(u8, full, "configure")) return own(it, try options.configure(w, it, words[2..]));
            if (!w.class.own_options and std.mem.eql(u8, full, "cget")) {
                if (words.len != 3) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} cget option\"", .{w.path});
                return own(it, try options.cget(w, it, words[2]));
            }
            if (try f(w, it, words)) |v| return own(it, v);
        };
    }
    if (w.class.bad_option_list.len > 0) return badSub(w, it, sub, subList(w, it));
    if (w.class.extra_subcommands.len == 0) return badSub(w, it, sub, "cget or configure");
    var list: std.ArrayList(u8) = .empty;
    const a = it.alloc();
    try list.appendSlice(a, "cget, configure");
    for (w.class.extra_subcommands, 0..) |n, i| {
        try list.appendSlice(a, if (i + 1 == w.class.extra_subcommands.len) ", or " else ", ");
        try list.appendSlice(a, n);
    }
    return badSub(w, it, sub, list.items);
}

/// The list of subcommands of the class for the release of Tk.
fn subList(w: *const Widget, it: *const ztcl.Interp) []const u8 {
    if (w.class.bad_option_list9.len > 0 and it.tcl9()) return w.class.bad_option_list9;
    return w.class.bad_option_list;
}

/// The error of an unknown subcommand, as in Tk: "ambiguous" when the
/// word is empty or starts more than one name, and "bad" otherwise.
fn badSub(w: *const Widget, it: *ztcl.Interp, sub: []const u8, names: []const u8) ztcl.Error {
    const kind = if (try startsMany(w, it, sub)) "ambiguous" else "bad";
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "{s} option \"{s}\": must be {s}", .{ kind, sub, names });
}

/// The full name of a subcommand of the class that starts with `sub`,
/// when one name only starts with it, and the name differs from `sub`.
fn expandSub(w: *const Widget, it: *ztcl.Interp, sub: []const u8) ztcl.Error!?[]const u8 {
    if (sub.len == 0) return null;
    const names = try subNames(w, it);
    var pick: ?[]const u8 = null;
    for (names) |n| {
        if (std.mem.eql(u8, n, sub)) return null;
        if (std.mem.startsWith(u8, n, sub)) {
            if (pick != null) return null;
            pick = n;
        }
    }
    return pick;
}

/// True when `sub` is empty or starts two names of subcommands or more.
fn startsMany(w: *const Widget, it: *ztcl.Interp, sub: []const u8) ztcl.Error!bool {
    if (sub.len == 0) return true;
    var count: usize = 0;
    for (try subNames(w, it)) |n| {
        if (std.mem.startsWith(u8, n, sub)) count += 1;
    }
    return count > 1;
}

/// The names of the subcommands of the class.
fn subNames(w: *const Widget, it: *ztcl.Interp) ztcl.Error![]const []const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    const a = it.alloc();
    if (w.class.bad_option_list.len > 0) {
        var parts = std.mem.splitSequence(u8, subList(w, it), ", ");
        while (parts.next()) |p| {
            const n = if (std.mem.startsWith(u8, p, "or ")) p[3..] else p;
            try names.append(a, n);
        }
    } else {
        try names.append(a, "cget");
        try names.append(a, "configure");
        for (w.class.extra_subcommands) |n| try names.append(a, n);
    }
    return names.items;
}

/// Makes a widget and its command. `path` must have an existing parent.
pub fn create(app: *App, class: *const Class, path: []const u8) ztcl.Error!*Widget {
    const it = app.it;
    if (path.len == 0 or path[0] != '.') {
        // A name with a dot that does not start with one names a parent
        // that cannot exist, so Tk reports the parent: "1" for "1.5".
        if (std.mem.lastIndexOfScalar(u8, path, '.')) |d| return options.failCode(it, "TK LOOKUP WINDOW", path[0..d], "bad window path name \"{s}\"", .{path[0..d]});
        return options.failCode(it, "TK VALUE WINDOW_PATH", null, "bad window path name \"{s}\"", .{path});
    }
    // Tk makes ".x" from "..x": the parent is "." and the name is "x".
    if (path.len > 2 and path[1] == '.' and std.mem.indexOfScalarPos(u8, path, 2, '.') == null) {
        return create(app, class, path[1..]);
    }
    const dot = std.mem.lastIndexOfScalar(u8, path, '.').?;
    const leaf = path[dot + 1 ..];
    // The name is the text after the last dot, and may be empty, as in
    // Tk: ".m." is the child "" of ".m", and ".m..a" the child "a" of
    // ".m.". The child "" of "." would be "." itself.
    if (path.len == 1 or std.mem.eql(u8, path, "..")) return options.failCode(it, "TK VALUE WINDOW EXISTS", null, "window name \"\" already exists in parent", .{});
    const parent_path = if (dot == 0) "." else path[0..dot];
    const parent = app.lookup(parent_path) orelse return options.failCode(it, "TK LOOKUP WINDOW", parent_path, "bad window path name \"{s}\"", .{parent_path});
    if (!parent.alive()) return it.fail("can't create window: parent has been destroyed", .{});
    if (leaf.len > 0 and std.ascii.isUpper(leaf[0])) return options.failCode(it, "TK VALUE WINDOW NOTCLASS", null, "window name starts with an upper-case letter: \"{s}\"", .{leaf});
    if (app.widgets.contains(path)) return options.failCode(it, "TK VALUE WINDOW EXISTS", null, "window name \"{s}\" already exists in parent", .{leaf});
    return try makeNode(app, class, path, parent);
}

/// Makes a node with no path checks. `App.init` uses it for ".".
pub fn makeNode(app: *App, class: *const Class, path: []const u8, parent: ?*Widget) ztcl.Error!*Widget {
    const gpa = app.gpa;
    const w = try gpa.create(Widget);
    errdefer gpa.destroy(w);
    const owned = try gpa.dupe(u8, path);
    errdefer gpa.free(owned);
    // Tk gives a new widget the size 1 by 1 until the first layout.
    w.* = .{ .app = app, .path = owned, .class = class, .tk_class = class.tk_class, .parent = parent, .geom = .{ .w = 1, .h = 1 }, .cfg_geom = .{ .w = 1, .h = 1 }, .req = .{ .w = 1, .h = 1 }, .serial = app.widget_serial };
    app.widget_serial +%= 1;
    w.window_id = next_window_id.fetchAdd(1, .monotonic);
    // A ttk widget makes its window at its creation, as the constructor
    // of generic/ttk/ttkWidget.c of Tk 8.6.16 does (#1105).
    w.has_window = std.mem.startsWith(u8, class.command, "ttk::");
    if (parent == null) w.tk_class = app.root_class;
    if (parent) |p| try p.children.append(gpa, w);
    errdefer if (parent) |p| {
        _ = p.children.pop();
    };
    try app.widgets.put(gpa, owned, w);
    errdefer _ = app.widgets.remove(owned);
    // The name of the command is in the memory of the interpreter, as the
    // name of a proc: a value of `info commands` keeps it after a destroy
    // frees the path.
    try app.it.register(try app.it.alloc().dupe(u8, owned), widgetCommand);
    errdefer {
        _ = app.it.commands.remove(owned);
        app.it.epoch += 1;
    }
    const handle = app.spare_handles orelse blk: {
        const h = try gpa.create(Handle);
        h.* = .{ .widget = null, .next = app.handles };
        app.handles = h;
        break :blk h;
    };
    app.spare_handles = handle.spare;
    handle.spare = null;
    handle.widget = w;
    errdefer handle.widget = null;
    w.handle = handle;
    const command = app.it.findCommand(owned).?;
    command.ctx = handle;
    command.on_delete = commandGone;
    handle.command = command;
    try options.initSlots(w, app.it);
    errdefer options.freeSlots(w);
    if (class.init) |f| f(w) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return app.it.fail("can't create window {s}: {s}", .{ path, @errorName(e) });
    };
    if (parent) |p| p.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    return w;
}

/// The first child that is alive. `destroy` of `wish` 8.6.16 deletes
/// the children in their order, the first child first (a run with
/// <Destroy> bindings).
fn firstAliveChild(w: *const Widget) ?*Widget {
    for (w.children.items) |c| if (c.alive()) return c;
    return null;
}

/// Deletes a widget, its children first, and its command. The order of
/// the steps follows `wish`. The memory stays until the App frees the
/// dead list. A call for a widget that is not alive has no effect.
pub fn destroy(w: *Widget) void {
    if (!w.alive()) return;
    const app = w.app;
    app.enter();
    defer app.leave();
    // The outer call keeps the answers of the children too: `release` of a
    // container takes them away.
    if (!app.closing and (w.parent == null or w.parent.?.alive())) keepLast(w);
    w.life = .destroying;
    app.segmentsChanged();
    if (w.cfg_mapped) @import("widgets/textdebug.zig").windowGone(w);
    // The window with the pointer: the window under the pointer gets
    // Enter at the idle time, when this one is gone.
    if (app.dispatch.hover == w and !app.closing) @import("dispatch.zig").hoverGone(app, w);
    release(w);
    while (firstAliveChild(w)) |c| destroy(c);
    // Each child that is left is destroying in an outer call of this function.
    for (w.children.items) |c| c.parent = null;
    w.children.clearRetainingCapacity();
    removeCommand(w);
    app.it.epoch += 1;
    if (!app.closing) {
        var ev: bind.WidgetEvent = .{ .type = .destroy, .widget = w, .serial = 0 };
        bind.deliver(app, &ev);
    }
    finish(w);
}

/// Keeps the answers of `winfo` for the `<Destroy>` bindings of `w` and
/// its children.
fn keepLast(w: *Widget) void {
    const cmds = @import("cmds.zig");
    const manager = cmds.winfoOf(w, .manager) catch return;
    const mapped = cmds.winfoOf(w, .ismapped) catch return;
    const viewable = cmds.winfoOf(w, .viewable) catch return;
    // The name of a manager is static.
    w.last = .{ .manager = manager.str, .mapped = mapped.int != 0, .viewable = viewable.int != 0 };
    for (w.children.items) |c| if (c.alive()) keepLast(c);
}

/// Removes each reference to the widget from the input, focus, animation, and layout state.
fn release(w: *Widget) void {
    const app = w.app;
    app.dispatch.forget(w);
    app.lens.forget(w);
    app.text_input.forget(w);
    focus.forget(app, w);
    @import("testcmds.zig").destroyed(w);
    anim.forget(app, w);
    @import("animate.zig").forget(app, w);
    if (w.isToplevel()) @import("layers.zig").release(app.gpa, app.atlas, &app.layer_cache, @intFromPtr(w));
    @import("grab.zig").forget(app, w);
    layout.destroyed(w);
}

/// The last step of `destroy`: from `destroying` to `dead`.
fn finish(w: *Widget) void {
    const app = w.app;
    // A Destroy binding can use `grid` on the widget again.
    release(w);
    if (w.hold.timer) |id| _ = app.loop.cancel(id);
    w.hold.timer = null;
    if (w.class.teardown) |f| f(w);
    // A frame of `wm manage` closes its window.
    if (w.wm_top == true and !w.class.is_toplevel) @import("widgets/toplevel.zig").closeWindow(w);
    @import("scroll.zig").forget(w);
    app.forgetMenuWm(w);
    app.bindings.removeTag(w.path);
    @import("grab.zig").dropTooltip(app, w.path);
    @import("attribtable.zig").forget(app, w.path);
    if (app.widget_gone) |f| f(app, w);
    _ = app.widgets.remove(w.path);
    app.styles.forget(w);
    if (w.parent) |p| {
        var i = p.children.items.len;
        while (i > 0) {
            i -= 1;
            if (p.children.items[i] == w) {
                _ = p.children.orderedRemove(i);
                break;
            }
        }
        p.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    }
    if (app.root == w) {
        app.root = null;
        @import("cmds.zig").appDestroyed(app);
    }
    w.parent = null;
    w.life = .dead;
    w.next_dead = app.dead.head;
    app.dead.head = w;
    app.dead.len += 1;
}

/// The delete of the widget command by a script: the handle forgets it.
pub fn commandGone(_: *ztcl.Interp, c: *ztcl.interp.Command) void {
    const h: *Handle = @ptrCast(@alignCast(c.ctx orelse return));
    h.command = null;
    // A delete of the command, such as `rename .b {}`, destroys the
    // widget, as in Tk. A delete of an import key leaves it.
    if (c.imported) return;
    const w = h.widget orelse return;
    const app = w.app;
    app.enter();
    defer app.leave();
    destroy(w);
    // A destroy that runs already ends later and keeps the handle.
    if (h.widget == null and !app.closing) spareHandle(app, h, c);
}

/// Takes the handle of a gone widget from its command, for the next widget.
fn spareHandle(app: *App, h: *Handle, c: *ztcl.interp.Command) void {
    if (c.ctx != @as(?*anyopaque, h)) return;
    c.ctx = null;
    h.spare = app.spare_handles;
    app.spare_handles = h;
}

/// Ends the command of the widget. The handle gets null at once. The key
/// of the path goes at once. A key from `rename` or `namespace import` goes
/// at the outermost `App.leave`, so a delete of a tree walks the table one time.
/// A command at its path with no import has no other key, so its delete
/// needs no walk: a destroy then costs the same with 10 or 10,000 commands.
fn removeCommand(w: *Widget) void {
    const app = w.app;
    const it = app.it;
    const h = w.handle orelse return;
    // The traces of `trace add command PATH delete` run while the command
    // is there, as in Tk. `rename PATH {}` ran them already, and then the
    // handle has no command.
    if (!app.closing) if (h.command) |c| ztcl.trace.commandEvent(it, c, c.name, "", 2) catch {};
    // The command loses the handle last. With no command known here, one
    // can still have it, and no other widget gets the handle. At the end
    // of the App no widget needs it.
    const command = if (app.closing) null else h.command;
    defer if (command) |c| spareHandle(app, h, c);
    h.widget = null;
    h.command = null;
    w.handle = null;
    if (it.commands.get(w.path)) |c| {
        if (c.ctx == @as(?*anyopaque, h)) {
            const other_keys = c.imported;
            _ = it.commands.remove(w.path);
            if (!other_keys) return;
        }
    }
    // A command that `interp hide` hid goes away with its widget too.
    var hi = it.hidden.iterator();
    while (hi.next()) |e| if (e.value_ptr.*.ctx == @as(?*anyopaque, h)) {
        _ = it.hidden.remove(e.key_ptr.*);
        break;
    };
    app.keys_pending = true;
}

/// Removes each command key of the handles that lost their widget.
pub fn dropGoneKeys(app: *App) void {
    if (!app.keys_pending) return;
    app.keys_pending = false;
    const it = app.it;
    // A remove during the walk is safe: the table does not move, and the walk needs no memory.
    var iter = it.commands.iterator();
    while (iter.next()) |e| {
        if (!isWidgetCommand(e.value_ptr.*)) continue;
        const h: ?*Handle = @ptrCast(@alignCast(e.value_ptr.*.ctx));
        if (h == null or h.?.widget == null) _ = it.commands.remove(e.key_ptr.*);
    }
    it.epoch += 1;
}

pub fn free(w: *Widget) void {
    const gpa = w.app.gpa;
    // A call that the widget queued for itself does not run after this.
    w.app.loop.dropCtx(w);
    if (w.class.deinit) |f| f(w);
    options.freeSlots(w);
    for (w.classes.items) |cl| gpa.free(cl);
    w.classes.deinit(gpa);
    w.freeBindtags();
    w.children.deinit(gpa);
    gpa.free(w.node_keys);
    w.placed.deinit(gpa);
    if (w.a11y) |t| t.destroy(gpa);
    if (w.picture) |p| {
        p.deinit(gpa);
        gpa.destroy(p);
    }
    gpa.free(w.path);
    gpa.destroy(w);
}
