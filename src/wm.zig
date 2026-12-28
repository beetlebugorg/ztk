//! The `wm` command for `.`, the `tk` command, and the window manager
//! state of the App. Each `wm` subcommand accepts `.` or a widget of
//! `toplevel`, and gives an error for another widget. A size that the script sets with `wm geometry` stops the
//! automatic window size from the layout. A `close` event runs the script
//! of `wm protocol . WM_DELETE_WINDOW`, or deletes `.`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("base/sort.zig");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const plat = @import("platform/platform.zig");
const options = @import("options.zig");
const kinds = @import("kinds.zig");
const app_mod = @import("app.zig");
const App = app_mod.App;
const Value = ztcl.Value;
const Widget = @import("widget.zig").Widget;
const toplevel = @import("widgets/toplevel.zig");

pub const State = struct {
    /// The place of the toplevel in the stacking order of the display: a
    /// larger value is higher. A map or a `raise` puts it on top, a
    /// `lower` at the bottom (`restackTop`).
    stack: i64 = 0,
    /// True after `lower`: a window with override-redirect stays where
    /// `lower` put it.
    lowered: bool = false,
    title: []u8 = &.{},
    /// True after `wm title` with a value, also an empty one.
    title_set: bool = false,
    /// The protocols of `wm protocol`, the newest first, owned.
    protocols: std.ArrayListUnmanaged(Protocol) = .empty,
    /// The size that the script set, or null.
    geometry: ?geom.Size = null,
    minsize: geom.Size = .{ .w = 1, .h = 1 },
    /// True after `wm minsize` with a size: the script chose the least
    /// size. Else the least size is the requested size of the content
    /// (`App.syncMinSize`), so a smaller window never cuts it off.
    minsize_set: bool = false,
    /// The least size that the backend has, or null before the first.
    min_sent: ?geom.Size = null,
    /// The largest size that the backend has, or null before the first.
    max_sent: ?geom.Size = null,
    maxsize: geom.Size = .{ .w = 10000, .h = 10000 },
    /// True after `wm maxsize` with a size. Else the largest size is the
    /// size of the screen, as in Tk.
    maxsize_set: bool = false,
    /// The geometry of an iconic window before a change on Windows: `wm
    /// geometry` gives it until the window comes back.
    iconic_geom: [48]u8 = undefined,
    iconic_geom_len: usize = 0,
    resizable: [2]bool = .{ true, true },
    /// The script of WM_DELETE_WINDOW, owned.
    delete_script: ?[]u8 = null,
    /// The script of WM_DELETE_WINDOW when it is a command value of ztcl
    /// (ztcl#2395), held: its text alone does not name the command
    /// (ztk#2247). It is the `held` of its protocol.
    delete_held: ?Value = null,
    withdrawn: bool = false,
    /// True while the window is withdrawn because its master is withdrawn
    /// or iconic: it comes back with the master, as a transient of Tk.
    follows: bool = false,
    /// The requested size of `.` at the last window size request.
    last_req: geom.Size = .{},
    /// The size of -width and -height at the last window size check.
    last_opt: geom.Size = .{},
    /// The size signature of the style set at the last layout
    /// (`StyleSet.sizeSignature`): a change restyles the window.
    media_sig: ?u64 = null,
    /// On a phone: the backend heard that the background of the window
    /// is dark, for the icons of the system bars over it.
    bars_dark: ?bool = null,
    /// The container of `toplevel -use` in this app, or null (embed.zig).
    embed: ?*@import("widget.zig").Widget = null,
    /// The id of the container in another process, or null (xembed.zig).
    embed_remote: ?i64 = null,
    /// The size of that container, from its last message.
    remote_size: geom.Size = .{},
    /// The position of `wm geometry +x+y`, which `wm geometry` gives back.
    pos: geom.Point = .{},
    /// The script gave a position with `wm geometry`: `pos` holds it, also
    /// before the first layout and after `wm geometry W {}`.
    pos_set: bool = false,
    iconic: bool = false,
    /// An idle update found the toplevel on the screen.
    map_seen: bool = false,
    /// An idle update laid out the toplevel: before it, `wm geometry`
    /// gives 1x1, the size of a new window of Tk.
    geom_seen: bool = false,
    /// The toplevel got its first Map event.
    mapped_once: bool = false,
    /// The place on the screen of the last Configure event.
    cfg_pos: ?geom.Point = null,
    /// A script set `wm colormapwindows`: the list stays as it is.
    colormaps_set: bool = false,
    /// The coordinates of `pos` that count from the right or the bottom
    /// edge of the screen: a minus in `wm geometry`, as `-0-0`.
    corner: [2]bool = .{ false, false },
    /// The `-menu` of the toplevel changed: the next frame gives the
    /// backend its bar.
    bar_pending: bool = false,
    /// The last resize came from the menu bar of the system, which wrapped
    /// (`event.resize.by_bar`).
    bar_resized: bool = false,
    /// A `wm geometry` ran since the last frame: a resize of the menu bar
    /// that comes in that time refits the window too (`refitAfterBar`).
    geom_asked: bool = false,
    /// The last widget with the focus in this toplevel, while the keyboard
    /// is in the window of another toplevel (focus.zig).
    focus_last: ?*@import("widget.zig").Widget = null,
    /// The insets of the last `insets` event of the window (`tk insets`).
    insets: geom.Insets = .{},
    keyboard: i32 = 0,
    /// The move of the widgets above the keyboard (`lift.zig`).
    lift: @import("lift.zig").State = .{},
    /// The title bar that the core draws (`titlebar.zig`).
    titlebar: @import("titlebar.zig").State = .{},
    /// The widgets in the title bar (`titlebar_content.zig`).
    content: @import("titlebar_content.zig").State = .{},
    /// The values of the subcommands that the window manager of ztk
    /// stores and gives back but does not use: iconname, group,
    /// transient, attributes, and the others. The keys are static, and
    /// the values are owned.
    props: std.StringArrayHashMapUnmanaged([]u8) = .empty,
    /// The path of the text or the listbox that holds the grid of the
    /// toplevel (`gridConfigured`), owned. Null when no widget holds it.
    grid_holder: ?[]u8 = null,
    /// True after `wm grid` with four empty values while a widget holds
    /// the grid. The grid stays away until that widget is configured
    /// again, as in Tk.
    grid_hidden: bool = false,

    pub const Protocol = struct { name: []u8, script: []u8, held: ?Value = null };

    pub fn deinit(s: *State, gpa: std.mem.Allocator) void {
        gpa.free(s.title);
        for (s.protocols.items) |p| {
            gpa.free(p.name);
            gpa.free(p.script);
        }
        s.protocols.deinit(gpa);
        if (s.grid_holder) |h| gpa.free(h);
        if (s.delete_script) |d| gpa.free(d);
        for (s.props.values()) |v| gpa.free(v);
        s.props.deinit(gpa);
    }

    pub fn prop(s: *const State, key: []const u8) []const u8 {
        return s.props.get(key) orelse "";
    }

    pub fn setProp(s: *State, gpa: std.mem.Allocator, key: []const u8, v: []const u8) !void {
        const copy = try gpa.dupe(u8, v);
        errdefer gpa.free(copy);
        const gop = try s.props.getOrPut(gpa, key);
        if (gop.found_existing) gpa.free(gop.value_ptr.*);
        gop.value_ptr.* = copy;
    }
};

const names = [_][]const u8{ "aspect", "attributes", "client", "colormapwindows", "command", "deiconify", "focusmodel", "forget", "frame", "geometry", "grid", "group", "iconbitmap", "iconify", "iconmask", "iconname", "iconphoto", "iconposition", "iconwindow", "manage", "maxsize", "minsize", "overrideredirect", "positionfrom", "protocol", "resizable", "sizefrom", "stackorder", "state", "title", "transient", "withdraw" };
const option_list = "aspect, attributes, client, colormapwindows, command, deiconify, focusmodel, forget, frame, geometry, grid, group, iconbitmap, iconify, iconmask, iconname, iconphoto, iconposition, iconwindow, manage, maxsize, minsize, overrideredirect, positionfrom, protocol, resizable, sizefrom, stackorder, state, title, transient, or withdraw";

/// The subcommands of Tk 9, with `iconbadge` (ztk#1065).
const names9 = names[0..12] ++ [_][]const u8{"iconbadge"} ++ names[12..];
const option_list9 = "aspect, attributes, client, colormapwindows, command, deiconify, focusmodel, forget, frame, geometry, grid, group, iconbadge, iconbitmap, iconify, iconmask, iconname, iconphoto, iconposition, iconwindow, manage, maxsize, minsize, overrideredirect, positionfrom, protocol, resizable, sizefrom, stackorder, state, title, transient, or withdraw";

fn findName(list: []const []const u8, text: []const u8) ?[]const u8 {
    var found: ?[]const u8 = null;
    for (list) |n| {
        if (std.mem.eql(u8, n, text)) return n;
        if (text.len > 0 and std.mem.startsWith(u8, n, text)) {
            if (found != null) return null;
            found = n;
        }
    }
    return found;
}

fn pairOf(a: std.mem.Allocator, x: i64, y: i64) !Value {
    return ztcl.value.newList(a, &.{ .{ .int = x }, .{ .int = y } });
}

/// Reads `WxH`, `WxH+X+Y`, or `WxH-X-Y`. The position is ignored.
fn parseGeometry(text: []const u8) ?geom.Size {
    const x = std.mem.indexOfScalar(u8, text, 'x') orelse return null;
    var i = x + 1;
    const wd = std.fmt.parseInt(i32, text[0..x], 10) catch return null;
    var j = i;
    while (j < text.len and text[j] >= '0' and text[j] <= '9') j += 1;
    if (j == i) return null;
    const ht = std.fmt.parseInt(i32, text[i..j], 10) catch return null;
    i = j;
    // An optional position: two signed numbers.
    var parts: usize = 0;
    while (i < text.len) {
        if (text[i] != '+' and text[i] != '-') return null;
        j = i + 1;
        while (j < text.len and text[j] >= '0' and text[j] <= '9') j += 1;
        if (j == i + 1) return null;
        parts += 1;
        i = j;
    }
    if (parts != 0 and parts != 2) return null;
    if (wd < 0 or ht < 0) return null;
    return .{ .w = wd, .h = ht };
}

/// A text or a listbox calls this after each configure. As in Tk, the
/// first one with `-setgrid 1` holds the grid of its toplevel, and the
/// others with `-setgrid 1` set no grid while it holds it. The holder
/// gives the grid up with `-setgrid 0` or when it is destroyed. A
/// configure of the holder gives back a grid that `wm grid` hid.
pub fn gridConfigured(w: *Widget) void {
    const app = w.app;
    const st = app.wmOf(w.toplevel());
    const v = options.get(w, "-setgrid").value;
    const on = v == .boolean and v.boolean;
    if (st.grid_holder) |h| {
        if (app.find(h) == null) {
            app.gpa.free(h);
            st.grid_holder = null;
        } else if (!std.mem.eql(u8, h, w.path)) return;
    }
    st.grid_hidden = false;
    if (on and st.grid_holder == null) {
        st.grid_holder = app.gpa.dupe(u8, w.path) catch return;
        // A new grid drops the size of `wm geometry`: the window gets the
        // size that its content requests, as in Tk.
        if (st.geometry != null) {
            st.geometry = null;
            st.last_req = .{ .w = 0, .h = 0 };
            w.toplevel().invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        }
    } else if (!on) if (st.grid_holder) |h| {
        app.gpa.free(h);
        st.grid_holder = null;
    };
}

/// The grid of the widget that holds the grid of a toplevel, as
/// `::ztk::priv::wmgrid` gives it, or an empty value.
fn heldGrid(app: *App, it: *ztcl.Interp, top: *Widget) ztcl.Error!Value {
    const st = app.wmOf(top);
    const h = st.grid_holder orelse return Value.empty;
    if (app.find(h) == null) {
        app.gpa.free(h);
        st.grid_holder = null;
        return Value.empty;
    }
    const words = [_]Value{ .{ .str = "::ztk::priv::wmgrid" }, .{ .str = h } };
    return it.eval(try it.str(try ztcl.value.newList(it.alloc(), &words)));
}

/// The value of `wm grid` for a toplevel. A text or a listbox with
/// -setgrid 1 holds the grid, as in Tk: its grid has priority over the
/// value of `wm grid`, unless `wm grid` with empty values hid it.
/// Without such a widget, the value of `wm grid` is the grid.
fn gridValue(app: *App, it: *ztcl.Interp, top: *Widget) ztcl.Error!Value {
    const st = app.wmOf(top);
    const held = try heldGrid(app, it, top);
    if ((try it.str(held)).len > 0) return if (st.grid_hidden) Value.empty else held;
    const t = try it.alloc().dupe(u8, st.prop("grid"));
    return if (t.len == 0) Value.empty else options.numberList(it, .pixels, t);
}

/// The grid of a toplevel: the base counts and the increments
/// (`gridValue`). Null when the toplevel has no grid.
fn gridOf(app: *App, it: *ztcl.Interp, top: *Widget) ztcl.Error!?[4]i32 {
    const v = try gridValue(app, it, top);
    const parts = try it.list(v);
    if (parts.len != 4) return null;
    var g: [4]i32 = undefined;
    for (parts, &g) |part, *slot| slot.* = std.fmt.parseInt(i32, try it.str(part), 10) catch return null;
    if (g[2] <= 0 or g[3] <= 0) return null;
    return g;
}

/// `wm option window ?arg ...?`
pub fn cmdWm(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return it.wrongArgs("wm option window ?arg ...?");
    const sub = try it.str(argv[1]);
    const list: []const []const u8 = if (it.tcl9()) names9 else &names;
    const name = findName(list, sub) orelse {
        // A prefix of more than one subcommand is ambiguous, as in Tk.
        const ambiguous = sub.len > 0 and for (list) |n| {
            if (std.mem.startsWith(u8, n, sub)) break true;
        } else false;
        return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "option", sub }, "{s} option \"{s}\": must be {s}", .{ if (ambiguous) "ambiguous" else "bad", sub, if (it.tcl9()) option_list9 else option_list });
    };
    if (argv.len < 3) return it.wrongArgs("wm option window ?arg ...?");
    const path = try it.str(argv[2]);
    const w = app.find(path) orelse blk: {
        // In a <Destroy> binding, a toplevel still answers and takes a
        // title, as in Tk. The other changes need a living window.
        const asks = argv.len == 3 and !for ([_][]const u8{ "deiconify", "forget", "iconify", "manage", "withdraw" }) |n| {
            if (eq(name, n)) break true;
        } else false;
        if (asks or eq(name, "title")) if (app.lookup(path)) |x| break :blk x;
        return options.badWindow(it, path);
    };
    return wmOn(w, name, argv[3..]);
}

/// `::ztk::priv::appname NAME`: the name of the app after `tk appname`. It
/// is the title of the main window until the program sets one.
pub fn cmdAppName(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::appname name");
    const app = App.of(it);
    const copy = try app.gpa.dupe(u8, try it.str(argv[1]));
    app.gpa.free(app.app_name);
    app.app_name = copy;
    const w = app.root orelse return Value.empty;
    if (app.wmOf(w).title_set) return Value.empty;
    if (app.winOf(w)) |win| app.platform.setTitle(win, copy);
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    return Value.empty;
}

/// `wm NAME W ARGS...` with the full name of the subcommand: the core of
/// the wm command and of the typed calls of the native API (`wmCall`).
pub fn wmOn(w: *Widget, name: []const u8, args: []const Value) ztcl.Error!Value {
    const app = w.app;
    const it = app.it;
    const path = w.path;
    if (eq(name, "manage")) return manage(app, it, w);
    if (eq(name, "forget")) return forget(app, w);
    // A menu of Tk on X11 is a toplevel with override-redirect.
    const is_menu = w.class == &@import("widgets/menu.zig").class;
    if (is_menu and eq(name, "overrideredirect") and args.len == 0) return .{ .int = 1 };
    // A menu is a toplevel of Tk, so `wm` accepts it (menuDraw-12.7, 13.2).
    if (!w.isToplevel() and !is_menu) return it.fail("window \"{s}\" isn't a top-level window", .{path});
    if (eq(name, "iconbadge")) {
        if (args.len != 1) return it.wrongArgs("wm iconbadge window badge");
        const badge = try it.str(args[0]);
        // On X11, Tk 9 draws the badge on the photo of
        // ::tk::icons::base_icon(WINDOW), which the script sets. ztk asks
        // for it only with `--windowingsystem x11`: its own backends show
        // the badge with no photo.
        const asked = (try it.getVarQuiet("::ztk::priv::windowingsystem")) != null;
        if (asked and std.mem.eql(u8, windowingOf(app), "x11")) {
            const key = try std.fmt.allocPrint(it.alloc(), "::tk::icons::base_icon({s})", .{path});
            const v = try it.getVarQuiet(key) orelse return it.fail("::tk::icons::base_icon({s}) must be set on X11", .{path});
            const img = try it.str(v);
            const photo = app.images.find(img);
            if (photo == null or !photo.?.isPhoto()) return it.fail("can't use \"{s}\" as iconphoto: not a photo image", .{img});
        }
        if (!@import("taskbar.zig").iconBadge(app, badge)) return it.fail("can't use \"{s}\" as icon badge", .{badge});
        return Value.empty;
    }
    const a = it.alloc();
    const st = app.wmOf(w);
    if (eq(name, "title")) {
        // The title is copied: the widget can go away while the value lives.
        if (args.len == 0) return .{ .str = try a.dupe(u8, if (st.title_set) st.title else if (w == app.root) app.app_name else w.name()) };
        if (args.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm title window ?newTitle?\"", .{});
        const t = try it.str(args[0]);
        const copy = try app.gpa.dupe(u8, t);
        app.gpa.free(st.title);
        st.title = copy;
        st.title_set = true;
        if (app.winOf(w)) |win| app.platform.setTitle(win, copy);
        // A drawn title bar shows the title.
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        return Value.empty;
    }
    if (eq(name, "geometry")) {
        if (args.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm geometry window ?newGeometry?\"", .{});
        // With a grid, the size is in grid units, as in Tk: the base
        // count is the requested size of the toplevel, and one unit more
        // is one increment more.
        const grid = try gridOf(app, it, w);
        if (grid != null) {
            app.ensureStyle(w);
            @import("layout.zig").measureNow(w);
        }
        // Tk on Windows gives the geometry of an iconic window from
        // before the change, until the window comes back (winWm-2.4).
        if (args.len == 0 and st.iconic and st.iconic_geom_len > 0)
            return .{ .str = try a.dupe(u8, st.iconic_geom[0..st.iconic_geom_len]) };
        if (args.len == 1 and st.iconic and st.iconic_geom_len == 0 and isWin32(app)) {
            const now = try it.str(try wmOn(w, "geometry", &.{}));
            if (now.len <= st.iconic_geom.len) {
                @memcpy(st.iconic_geom[0..now.len], now);
                st.iconic_geom_len = now.len;
            }
        }
        if (args.len == 0) {
            // The title bar that the core draws is outside the size, as a frame of the system is.
            var size: geom.Size = .{ .w = w.geom.w, .h = w.geom.h - @import("titlebar.zig").height(w) };
            if (grid) |g| size = .{ .w = g[0] + @divTrunc(size.w - w.req.w, g[2]), .h = g[1] + @divTrunc(size.h - w.req.h, g[3]) };
            // Before its first layout, a window that the script gave no
            // size is 1x1 at the position of the script, else at +0+0, as
            // in Tk, also when the window of the system has a place already
            // (wm-deiconify-2.3).
            if (!st.geom_seen and st.geometry == null and grid == null) {
                if (st.embed == null and st.embed_remote == null) {
                    if (!st.pos_set) return .{ .str = try a.dupe(u8, "1x1+0+0") };
                    return .{ .str = try std.fmt.allocPrint(a, "1x1{s}{d}{s}{d}", .{ if (st.corner[0]) "-" else "+", st.pos.x, if (st.corner[1]) "-" else "+", st.pos.y }) };
                }
                size = .{ .w = 1, .h = 1 };
            }
            // An embedded toplevel is at the corner of its container.
            if (st.embed != null or st.embed_remote != null) return .{ .str = try std.fmt.allocPrint(a, "{d}x{d}+0+0", .{ size.w, size.h }) };
            const pos = geometryPlace(app, w);
            return .{ .str = try std.fmt.allocPrint(a, "{d}x{d}{s}{d}{s}{d}", .{ size.w, size.h, if (st.corner[0]) "-" else "+", pos.x, if (st.corner[1]) "-" else "+", pos.y }) };
        }
        const t0 = try it.str(args[0]);
        // X11 geometry strings can start with "=".
        const t = if (t0.len > 0 and t0[0] == '=') t0[1..] else t0;
        if (t0.len == 0) {
            st.geometry = null;
            // The next layout gives the window its requested size again.
            st.last_req = .{ .w = 0, .h = 0 };
            w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            return Value.empty;
        }
        // A position alone, such as +300+300, moves the window and
        // keeps its size.
        if (t.len == 0) return it.fail("bad geometry specifier \"{s}\"", .{t0});
        if (t[0] == '+' or t[0] == '-') {
            const p = parsePosition(t) orelse return it.fail("bad geometry specifier \"{s}\"", .{t0});
            if (st.embed != null or st.embed_remote != null) return Value.empty;
            st.corner = cornerOf(t);
            st.pos = distance(p, st.corner);
            st.pos_set = true;
            try positionByUser(app, st);
            refitAfterBar(w, st);
            placeWindow(app, w);
            // The next frame reports the move with Configure.
            w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = false });
            return Value.empty;
        }
        if (std.mem.indexOfAny(u8, t, "+-")) |k| if (parsePosition(t[k..])) |p| if (st.embed == null and st.embed_remote == null) {
            st.corner = cornerOf(t[k..]);
            st.pos = distance(p, st.corner);
            st.pos_set = true;
            try positionByUser(app, st);
            placeWindow(app, w);
        };
        var size = parseGeometry(t) orelse return it.fail("bad geometry specifier \"{s}\"", .{t0});
        if (grid) |g| size = .{
            .w = w.req.w +| (std.math.clamp(size.w, 0, app_mod.max_window) - g[0]) *| g[2],
            .h = w.req.h +| (std.math.clamp(size.h, 0, app_mod.max_window) - g[1]) *| g[3],
        };
        st.geometry = .{ .w = std.math.clamp(size.w, 1, app_mod.max_window), .h = std.math.clamp(size.h, 1, app_mod.max_window) };
        @import("titlebar.zig").setGeometry(app, w);
        return Value.empty;
    }
    if (eq(name, "minsize") or eq(name, "maxsize")) {
        const is_min = eq(name, "minsize");
        const cur = if (is_min) &st.minsize else &st.maxsize;
        if (args.len == 0 and !is_min and !st.maxsize_set) {
            const s = @import("cmds.zig").screenSize(app);
            return pairOf(a, s.w, s.h);
        }
        if (args.len == 0) return pairOf(a, cur.w, cur.h);
        if (args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm {s} window ?width height?\"", .{name});
        // Tk 9 reads a screen distance, and names it in the message.
        const what = if (it.tcl9()) "screen distance" else "integer";
        const wd = options.parsePixels(try it.str(args[0]), app.scaling) orelse return it.fail("expected {s} but got \"{s}\"", .{ what, try it.str(args[0]) });
        const ht = options.parsePixels(try it.str(args[1]), app.scaling) orelse return it.fail("expected {s} but got \"{s}\"", .{ what, try it.str(args[1]) });
        cur.* = .{ .w = wd, .h = ht };
        // The next frame gives the backend the least size (App.syncMinSize).
        if (is_min) st.minsize_set = true else st.maxsize_set = true;
        w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        return Value.empty;
    }
    if (eq(name, "resizable")) {
        if (args.len == 0) return pairOf(a, @intFromBool(st.resizable[0]), @intFromBool(st.resizable[1]));
        if (args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm resizable window ?width height?\"", .{});
        for (args, 0..) |v, i| {
            const t = try it.str(v);
            st.resizable[i] = options.parseBool(t) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
        }
        // A drawn title bar has the maximize button only for a resizable
        // window. The layout sends the new limits (App.syncMinSize).
        w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
        return Value.empty;
    }
    if (eq(name, "protocol")) {
        if (args.len > 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm protocol window ?name? ?command?\"", .{});
        if (args.len == 0) {
            const vs = try a.alloc(Value, st.protocols.items.len);
            for (st.protocols.items, vs) |p, *v| v.* = .{ .str = try a.dupe(u8, p.name) };
            return ztcl.value.newList(a, vs);
        }
        const proto = try it.str(args[0]);
        const is_delete = eq(proto, "WM_DELETE_WINDOW");
        var at: ?usize = null;
        for (st.protocols.items, 0..) |p, i| if (eq(p.name, proto)) {
            at = i;
        };
        if (args.len == 1) {
            const i = at orelse return Value.empty;
            return st.protocols.items[i].held orelse .{ .str = try a.dupe(u8, st.protocols.items[i].script) };
        }
        // A new command puts the protocol first, as in Tk.
        if (at) |i| {
            const old = st.protocols.orderedRemove(i);
            app.gpa.free(old.name);
            app.gpa.free(old.script);
            if (old.held) |v| it.release(v);
        }
        const held: ?Value = if (it.holdsCommandValue(args[1])) args[1] else null;
        const script_text = try it.str(args[1]);
        if (script_text.len > 0) {
            const nm = try app.gpa.dupe(u8, proto);
            errdefer app.gpa.free(nm);
            const sc = try app.gpa.dupe(u8, script_text);
            errdefer app.gpa.free(sc);
            try st.protocols.insert(app.gpa, 0, .{ .name = nm, .script = sc, .held = held });
            if (held) |v| try it.hold(v);
        }
        if (is_delete) {
            const script = try it.str(args[1]);
            if (st.delete_script) |old| app.gpa.free(old);
            st.delete_script = if (script.len == 0) null else try app.gpa.dupe(u8, script);
            st.delete_held = held;
        }
        return Value.empty;
    }
    if (eq(name, "withdraw") or eq(name, "deiconify")) {
        if (args.len != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm {s} window\"", .{name});
        if (iconOwner(app, w)) |o| return it.fail("can't {s} {s}: it is an icon for {s}", .{ name, w.path, o.path });
        // Tk on Windows asks the container, which does not support it.
        if (eq(name, "deiconify") and embedded(st)) return if (isWin32(app)) it.fail("can't deiconify {s}: the container does not support the request", .{w.path}) else it.fail("can't deiconify {s}: it is an embedded window", .{w.path});
        const hidden = st.withdrawn or st.iconic;
        st.withdrawn = eq(name, "withdraw");
        st.follows = false;
        if (!st.withdrawn) setIconic(app, w, st, false);
        // A window that comes back goes on top, as a map of X11 does.
        if (!st.withdrawn and hidden) restackTop(app, w, true);
        // A toplevel that an idle update saw maps at once, as in wish; a
        // new one maps when the event loop is idle.
        if (!st.withdrawn and hidden and st.geom_seen and w.mapped) st.map_seen = true;
        showWindow(app, w, !st.withdrawn);
        followMaster(app, w, st.withdrawn);
        // The window under the pointer can change.
        if (hidden != st.withdrawn) @import("dispatch.zig").queueRehover(app);
        // On Windows, Tk raises a window that it deiconifies and gives it
        // the focus.
        if (!st.withdrawn and eq(windowingOf(app), "win32")) {
            restackTop(app, w, true);
            @import("focus.zig").set(app, st.focus_last orelse w);
        }
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        return Value.empty;
    }
    if (eq(name, "state")) {
        if (args.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm state window ?state?\"", .{});
        if (args.len == 0) return .{ .str = if (iconOwner(app, w) != null) "icon" else if (st.withdrawn) "withdrawn" else if (iconicNow(app, w)) "iconic" else if (isZoomed(app, w) or keptZoomed(app, st)) "zoomed" else "normal" };
        const t = try it.str(args[0]);
        // The headless and direct backends have no icons: an iconic or
        // zoomed window stays on the screen, and `wm state` gives the state.
        // A backend with the zoomed state maximizes the window, or puts
        // it back for `normal`.
        if ((eq(t, "normal") or eq(t, "zoomed")) and app.platform.vtable.windowZoomed != null) {
            st.setProp(app.gpa, "-zoomed", if (eq(t, "zoomed")) "1" else "0") catch return it.memError();
            applyState(app, w, st);
        }
        // With no zoomed state in the backend, Tk on Windows still gives
        // back the state it was given: the attribute -zoomed keeps it.
        if ((eq(t, "normal") or eq(t, "zoomed")) and isWin32(app) and app.platform.vtable.windowZoomed == null)
            st.setProp(app.gpa, "-zoomed", if (eq(t, "zoomed")) "1" else "0") catch return it.memError();
        if (eq(t, "normal") or eq(t, "zoomed")) {
            if (st.withdrawn or st.iconic) restackTop(app, w, true);
            st.withdrawn = false;
            st.follows = false;
            setIconic(app, w, st, false);
            showWindow(app, w, true);
            followMaster(app, w, false);
        } else if (eq(t, "withdrawn")) {
            st.withdrawn = true;
            st.follows = false;
            st.iconic = false;
            showWindow(app, w, false);
            followMaster(app, w, true);
        } else if (eq(t, "iconic") or eq(t, "icon")) {
            try checkIconify(app, it, w, st);
            st.withdrawn = false;
            setIconic(app, w, st, true);
            followMaster(app, w, true);
        } else {
            // Tk on X11 lists no zoomed state, as Tk on Windows and macOS
            // do. Tk 9.1 sorts the states (WmStateCmd of tkUnixWm.c).
            const x11 = eq(windowingOf(app), "x11");
            const z = if (it.tcl9())
                (if (x11) "iconic, normal, or withdrawn" else "iconic, normal, withdrawn, or zoomed")
            else if (x11) "normal, iconic, or withdrawn" else "normal, iconic, withdrawn, or zoomed";
            return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "argument", t }, "bad argument \"{s}\": must be {s}", .{ t, z });
        }
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        return Value.empty;
    }
    if (eq(name, "iconify")) {
        if (args.len != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm iconify window\"", .{});
        // Tk on Windows asks the container, which does not support it.
        // Tk 9 quotes the name.
        if (embedded(st) and isWin32(app)) return if (it.tcl9()) it.fail("can't iconify \"{s}\": the container does not support the request", .{w.path}) else it.fail("can't iconify {s}: the container does not support the request", .{w.path});
        if (embedded(st)) return if (it.tcl9()) it.fail("can't iconify \"{s}\": it is an embedded window", .{w.path}) else it.fail("can't iconify {s}: it is an embedded window", .{w.path});
        try checkIconify(app, it, w, st);
        // A withdrawn window becomes iconic, as in Tk.
        st.withdrawn = false;
        setIconic(app, w, st, true);
        followMaster(app, w, true);
        // The next frame reports the Unmap.
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        return Value.empty;
    }
    if (eq(name, "stackorder")) return stackorder(app, it, w, args);
    if (eq(name, "frame") and args.len != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm frame window\"", .{});
    if (eq(name, "frame")) return .{ .str = try std.fmt.allocPrint(a, "0x{x}", .{@import("widget.zig").windowId(w)}) };
    if (eq(name, "attributes")) return attributes(app, w, st, args);
    if (eq(name, "overrideredirect")) {
        if (args.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm overrideredirect window ?boolean?\"", .{});
        if (args.len == 0) return .{ .int = @intFromBool(options.parseBool(st.prop("overrideredirect")) orelse false) };
        const t = try it.str(args[0]);
        const b = options.parseBool(t) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
        try st.setProp(app.gpa, "overrideredirect", if (b) "1" else "0");
        // A window with override-redirect has no title bar: no drawn one,
        // and no frame of the system.
        applyState(app, w, st);
        w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        return Value.empty;
    }
    if (eq(name, "focusmodel")) {
        if (args.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm focusmodel window ?active|passive?\"", .{});
        if (args.len == 0) return .{ .str = try a.dupe(u8, if (st.prop("focusmodel").len > 0) st.prop("focusmodel") else "passive") };
        const t = try it.str(args[0]);
        if (!eq(t, "active") and !eq(t, "passive")) return it.fail("bad argument \"{s}\": must be active or passive", .{t});
        try st.setProp(app.gpa, "focusmodel", t);
        return Value.empty;
    }
    if (eq(name, "transient")) {
        if (args.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm transient window {s}\"", .{if (it.tcl9()) "?window?" else "?master?"});
        // A master that is gone leaves no transient, as in Tk.
        if (args.len == 0) return .{ .str = try a.dupe(u8, if (masterOf(app, w)) |m| m.path else "") };
        const t = try it.str(args[0]);
        if (t.len == 0) {
            try st.setProp(app.gpa, "transient", "");
            return Value.empty;
        }
        const given = app.find(t) orelse return options.badWindow(it, t);
        // The master is the toplevel of the window.
        const m = given.toplevel();
        if (iconOwner(app, w)) |o| return it.fail("can't make \"{s}\" a transient: it is an icon for {s}", .{ w.path, o.path });
        if (iconOwner(app, m)) |o| return it.fail("can't make \"{s}\" a {s}: it is an icon for {s}", .{ m.path, if (it.tcl9()) "container" else "master", o.path });
        // The chain of masters from M must not reach W.
        var c: ?*Widget = m;
        var steps: usize = 0;
        while (c) |cw| : (steps += 1) {
            if (cw == w or steps > app.tops.items.len + 1) return if (it.tcl9()) it.failCode("TK WM TRANSIENT SELF", "can't set \"{s}\" as container: would cause management loop", .{m.path}) else it.failCode("TK WM TRANSIENT SELF", "setting \"{s}\" as master creates a transient/master cycle", .{m.path});
            c = masterOf(app, cw);
        }
        try st.setProp(app.gpa, "transient", m.path);
        // A transient of a withdrawn or iconic master is withdrawn
        // until the master comes back.
        const ms = app.wmOf(m);
        if ((ms.withdrawn or ms.iconic) and !st.withdrawn) {
            st.withdrawn = true;
            st.follows = true;
            showWindow(app, w, false);
        }
        return Value.empty;
    }
    // The other subcommands store one value and give it back: iconname,
    // iconbitmap, iconmask, iconphoto, iconposition, iconwindow, group,
    // client, command, colormapwindows, positionfrom, sizefrom, aspect,
    // and grid.
    const key: []const u8 = name;
    if (eq(name, "iconphoto") and args.len == 0)
        return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm iconphoto window ?-default? image1 ?image2 ...?\"", .{});
    // Tk on Windows takes `wm iconbitmap window ?-default? ?image?`.
    if (eq(name, "iconbitmap") and isWin32(app) and args.len > 1) {
        if (args.len > 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm iconbitmap window ?-default? ?image?\"", .{});
        const opt = try it.str(args[0]);
        if (!eq(opt, "-default")) return it.fail("illegal option \"{s}\" must be \"-default\"", .{opt});
        return wmOn(w, name, args[1..]);
    }
    try checkValue(app, it, w, name, args);
    // The icon window of Tk ends with the destroy of its toplevel.
    if (args.len == 0 and eq(name, "iconwindow") and iconOf(app, st) == null) return Value.empty;
    if (args.len == 0 and eq(name, "grid")) return gridValue(app, it, w);
    if (args.len == 0 and eq(name, "colormapwindows")) {
        if (!st.colormaps_set) return colormapWindows(app, w);
        // A window that is gone leaves the list, as in Tk.
        var keep: std.ArrayListUnmanaged(Value) = .empty;
        for (try it.list(.{ .str = st.prop(key) })) |item| if (app.find(try it.str(item)) != null) try keep.append(a, item);
        return ztcl.value.newList(a, keep.items);
    }
    if (eq(name, "colormapwindows")) st.colormaps_set = true;
    if (args.len == 0) {
        const t = try a.dupe(u8, st.prop(key));
        // Tk gives a list of integers here (ztk#2515).
        if (t.len > 0 and (eq(name, "aspect") or eq(name, "iconposition"))) return options.numberList(it, .pixels, t);
        return .{ .str = t };
    }
    // Empty values take the value away, as in Tk.
    if (eq(name, "aspect") or eq(name, "iconposition")) {
        var empty = true;
        for (args) |word| if ((try it.str(word)).len > 0) {
            empty = false;
        };
        if (empty) {
            try st.setProp(app.gpa, key, "");
            return Value.empty;
        }
    }
    if (eq(name, "iconphoto") or eq(name, "aspect") or eq(name, "grid") or eq(name, "iconposition")) {
        var words = args;
        const default = words.len > 0 and eq(try it.str(words[0]), "-default");
        if (default) words = words[1..];
        if (eq(name, "iconphoto")) {
            if (words.len == 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm iconphoto window ?-default? image1 ?image2 ...?\"", .{});
            // The pixels of each photo go to the backend now, as Tk gives
            // them to the window manager at the call.
            const icons = try a.alloc(plat.TrayIcon, words.len);
            for (words, icons) |word, *icon| {
                const n = try it.str(word);
                const p = app.images.find(n) orelse return it.fail("can't use \"{s}\" as iconphoto: not a photo image", .{n});
                // Tk on macOS and Windows makes an icon of the pixels at
                // once, and an empty photo is an error (wm-iconphoto-1.5.1
                // of Tk); on X11 it is no error.
                if ((p.width == 0 or p.height == 0) and !eq(windowingOf(app), "x11"))
                    return it.fail("failed to create an iconphoto with image \"{s}\"", .{n});
                icon.* = .{ .width = p.width, .height = p.height, .pixels = p.pixels };
            }
            if (app.winOf(w)) |win| app.platform.setIcon(win, icons, default);
        }
        // Four empty values take the grid away, as in Tk.
        if (eq(name, "grid") and words.len == 4) {
            var empty = true;
            for (words) |word| if ((try it.str(word)).len > 0) {
                empty = false;
            };
            if (empty) {
                try st.setProp(app.gpa, key, "");
                st.grid_hidden = (try it.str(try heldGrid(app, it, w))).len > 0;
                return Value.empty;
            }
            // A text or a listbox with -setgrid 1 holds the grid: Tk
            // ignores the values, also while the grid is hidden.
            if ((try it.str(try heldGrid(app, it, w))).len > 0) return Value.empty;
        }
        try st.setProp(app.gpa, key, try it.str(try ztcl.value.newList(a, words)));
        return Value.empty;
    }
    var value = try it.str(args[0]);
    // positionfrom and sizefrom take a short form of user or program.
    if ((eq(name, "positionfrom") or eq(name, "sizefrom")) and value.len > 0)
        value = if (std.mem.startsWith(u8, "user", value)) "user" else "program";
    // The old icon window of Tk on X11 becomes withdrawn, and the new
    // one leaves the screen until the window manager shows it as the icon.
    const old_icon = if (eq(name, "iconwindow")) iconOf(app, st) else null;
    try st.setProp(app.gpa, key, value);
    if (eq(name, "iconwindow")) {
        var buf: [24]u8 = undefined;
        const icon = app.find(value);
        const ser = if (icon) |i| std.fmt.bufPrint(&buf, "{d}", .{i.serial}) catch unreachable else "";
        try st.setProp(app.gpa, "iconserial", ser);
        if (old_icon) |o| if (o != icon) hideIcon(app, o);
        if (icon) |i| if (old_icon != icon) hideIcon(app, i);
    }
    return Value.empty;
}

/// The windows of a toplevel with a colormap of their own (`-colormap`),
/// in the order of their creation, then the toplevel, as Tk gives them
/// until a script sets the list.
fn colormapWindows(app: *App, top: *Widget) ztcl.Error!Value {
    var list: std.ArrayListUnmanaged(Value) = .empty;
    const a = app.it.alloc();
    try addColormaps(app, top, top, &list);
    if (list.items.len > 0) try list.append(a, .{ .str = try a.dupe(u8, top.path) });
    return ztcl.value.newList(a, list.items);
}

fn addColormaps(app: *App, top: *Widget, w: *Widget, list: *std.ArrayListUnmanaged(Value)) ztcl.Error!void {
    for (w.children.items) |c| {
        if (c.isToplevel()) continue;
        for (c.class.specs, 0..) |spec, i| if (eq(spec.name, "-colormap")) {
            const v = c.opts[i].text;
            if (v.len > 0 and !eq(v, top.path)) try list.append(app.it.alloc(), .{ .str = try app.it.alloc().dupe(u8, c.path) });
        };
        try addColormaps(app, top, c, list);
    }
}

/// A position of `wm geometry` comes from the user, as in Tk, when
/// `wm positionfrom` names no source yet.
fn positionByUser(app: *App, st: *State) !void {
    if (st.prop("positionfrom").len == 0) try st.setProp(app.gpa, "positionfrom", "user");
}

/// The icon window of a state, or null.
fn iconOf(app: *App, st: *const State) ?*Widget {
    const icon = app.find(st.prop("iconwindow")) orelse return null;
    return if (icon.isToplevel() and isIconOf(st, icon)) icon else null;
}

/// Takes an icon window, or an old one, off the screen.
fn hideIcon(app: *App, icon: *Widget) void {
    const st = app.wmOf(icon);
    st.withdrawn = true;
    st.follows = false;
    st.iconic = false;
    showWindow(app, icon, false);
}

/// The toplevel whose icon window is W, or null.
fn iconOwner(app: *App, w: *Widget) ?*Widget {
    if (app.root) |r| if (r != w and isIconOf(app.wmOf(r), w)) return r;
    for (app.tops.items) |t| if (t != w and isIconOf(app.wmOf(t), w)) return t;
    return null;
}

/// True when W is the icon window of the state: the path and the serial
/// match, so a new window with the path of a destroyed icon is no icon.
fn isIconOf(st: *const State, w: *const Widget) bool {
    if (!eq(st.prop("iconwindow"), w.path)) return false;
    var buf: [24]u8 = undefined;
    const ser = std.fmt.bufPrint(&buf, "{d}", .{w.serial}) catch return false;
    return eq(st.prop("iconserial"), ser);
}

/// The master of the transient W, or null when it has none or the
/// master is gone.
fn masterOf(app: *App, w: *Widget) ?*Widget {
    const p = app.wmOf(w).prop("transient");
    if (p.len == 0) return null;
    const m = app.find(p) orelse return null;
    return if (m.isToplevel()) m else null;
}

/// The transients of MASTER follow it: with HIDE, each shown transient
/// is withdrawn; else each transient that the master withdrew comes back.
fn followMaster(app: *App, master: *Widget, hide: bool) void {
    for (app.tops.items) |t| {
        if (t == master or masterOf(app, t) != master) continue;
        const ts = app.wmOf(t);
        if (hide and !ts.withdrawn) {
            ts.withdrawn = true;
            ts.follows = true;
            showWindow(app, t, false);
        } else if (!hide and ts.follows) {
            ts.withdrawn = false;
            ts.follows = false;
            showWindow(app, t, true);
        } else continue;
        t.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    }
}

/// The checks of Tk before a toplevel becomes an icon.
fn checkIconify(app: *App, it: *ztcl.Interp, w: *Widget, st: *State) ztcl.Error!void {
    if (options.parseBool(st.prop("overrideredirect")) orelse false)
        return it.fail("can't iconify \"{s}\": override-redirect flag is set", .{w.path});
    if (masterOf(app, w) != null) return it.fail("can't iconify \"{s}\": it is a transient", .{w.path});
    // Tk 9.1 quotes both names (WmIconifyCmd of tkUnixWm.c).
    if (iconOwner(app, w)) |o| {
        if (it.tcl9()) return it.fail("can't iconify \"{s}\": it is an icon for \"{s}\"", .{ w.path, o.path });
        return it.fail("can't iconify {s}: it is an icon for {s}", .{ w.path, o.path });
    }
}

/// The words of each subcommand that stores a value, as `wm` of Tk 8.6
/// checks them: the count, the type of each word, and the range.
fn checkValue(app: *App, it: *ztcl.Interp, w: *Widget, name: []const u8, args: []const Value) ztcl.Error!void {
    const Usage = struct { name: []const u8, usage: []const u8, max: usize };
    const usages = [_]Usage{
        .{ .name = "aspect", .usage = "?minNumer minDenom maxNumer maxDenom?", .max = 4 },
        .{ .name = "grid", .usage = "?baseWidth baseHeight widthInc heightInc?", .max = 4 },
        .{ .name = "iconposition", .usage = "?x y?", .max = 2 },
        .{ .name = "client", .usage = "?name?", .max = 1 },
        .{ .name = "colormapwindows", .usage = "?windowList?", .max = 1 },
        .{ .name = "command", .usage = "?value?", .max = 1 },
        .{ .name = "group", .usage = "?pathName?", .max = 1 },
        .{ .name = "iconbitmap", .usage = "?bitmap?", .max = 1 },
        .{ .name = "iconmask", .usage = "?bitmap?", .max = 1 },
        .{ .name = "iconname", .usage = "?newName?", .max = 1 },
        .{ .name = "iconwindow", .usage = "?pathName?", .max = 1 },
        .{ .name = "positionfrom", .usage = "?user/program?", .max = 1 },
        .{ .name = "sizefrom", .usage = "?user|program?", .max = 1 },
    };
    for (usages) |u| {
        if (!eq(u.name, name)) continue;
        if (args.len != 0 and args.len != u.max) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm {s} window {s}\"", .{ name, u.usage });
        break;
    }
    if (args.len == 0) return;
    if (eq(name, "aspect") or eq(name, "grid") or eq(name, "iconposition")) {
        var nums: [4]i64 = undefined;
        var empty = true;
        for (args) |word| if ((try it.str(word)).len > 0) {
            empty = false;
        };
        if (empty) return;
        for (args, 0..) |word, i| nums[i] = try options.intArg(it, word);
        if (eq(name, "aspect")) {
            for (nums) |n| if (n <= 0) return it.fail("aspect number can't be <= 0", .{});
        } else if (eq(name, "grid")) {
            if (nums[0] < 0) return it.fail("baseWidth can't be < 0", .{});
            if (nums[1] < 0) return it.fail("baseHeight can't be < 0", .{});
            if (nums[2] <= 0) return it.fail("widthInc can't be <= 0", .{});
            if (nums[3] <= 0) return it.fail("heightInc can't be <= 0", .{});
        }
        return;
    }
    const text = try it.str(args[0]);
    if (eq(name, "colormapwindows") or eq(name, "command")) {
        const items = try it.list(args[0]);
        if (eq(name, "colormapwindows")) for (items) |item| {
            const p = try it.str(item);
            if (app.find(p) == null) return options.badWindow(it, p);
        };
    } else if (eq(name, "group") and text.len > 0) {
        if (app.find(text) == null) return options.badWindow(it, text);
    } else if ((eq(name, "iconbitmap") or eq(name, "iconmask")) and text.len > 0) {
        if (!options.isBitmap(text)) return it.fail("bitmap \"{s}\" not defined", .{text});
    } else if ((eq(name, "positionfrom") or eq(name, "sizefrom")) and text.len > 0) {
        if (!std.mem.startsWith(u8, "user", text) and !std.mem.startsWith(u8, "program", text))
            return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "argument", text }, "bad argument \"{s}\": must be program or user", .{text});
    } else if (eq(name, "iconwindow") and text.len > 0) {
        const icon = app.find(text) orelse return options.badWindow(it, text);
        if (!icon.isToplevel()) return it.fail("can't use {s} as icon window: not at top level", .{text});
        if (iconOwner(app, icon)) |o| if (o != w) return it.fail("{s} is already an icon for {s}", .{ text, o.path });
    }
}

/// Minimizes the window of a toplevel, or puts it back (ztk#1096). The
/// state stays in `iconic` on a backend with no window or no icons.
/// Hides the window of a withdrawn toplevel, or shows it again.
fn showWindow(app: *App, w: *Widget, on: bool) void {
    const win = app.winOf(w) orelse return;
    app.platform.setVisible(win, on);
}

fn setIconic(app: *App, w: *Widget, st: *State, on: bool) void {
    const was = st.iconic;
    st.iconic = on;
    if (!on) st.iconic_geom_len = 0;
    const win = app.winOf(w) orelse return;
    if (on or was or app.platform.windowIconic(win) == true) app.platform.setIconic(win, on);
}

/// True when the window of a toplevel is minimized now. The user can
/// minimize the window, or put it back, with the system.
pub fn iconicNow(app: *App, w: *Widget) bool {
    const st = app.wmOf(w);
    if (app.winOf(w)) |win| if (app.platform.windowIconic(win)) |on| {
        st.iconic = on;
    };
    return st.iconic;
}

/// True when the backend has the zoomed state and the window is
/// maximized now.
fn isZoomed(app: *App, w: *Widget) bool {
    const win = app.winOf(w) orelse return false;
    return app.platform.windowZoomed(win) orelse false;
}

/// Gives the backend the state of the window from its attributes
/// (ztk#68).
fn applyState(app: *App, w: *Widget, st: *State) void {
    const win = app.winOf(w) orelse return;
    app.platform.setWindowState(win, .{
        .fullscreen = options.parseBool(st.prop("-fullscreen")) orelse false,
        .topmost = options.parseBool(st.prop("-topmost")) orelse false,
        .zoomed = options.parseBool(st.prop("-zoomed")) orelse false,
        .override = options.parseBool(st.prop("overrideredirect")) orelse false,
    });
}

/// The attributes of `wm attributes` that Tk 8.6 has for a windowing
/// system, in the order of wish, with their defaults. The listing and
/// the error of an unknown name give these.
const Attr = struct { name: []const u8, default: []const u8 };
const x11_attrs = [_]Attr{ .{ .name = "-alpha", .default = "1.0" }, .{ .name = "-topmost", .default = "0" }, .{ .name = "-zoomed", .default = "0" }, .{ .name = "-fullscreen", .default = "0" }, .{ .name = "-type", .default = "" } };
/// Tk 9.1 on X11 sorts the attributes (WmAttributeNames of tkUnixWm.c).
const x11_attrs9 = [_]Attr{ .{ .name = "-alpha", .default = "1.0" }, .{ .name = "-fullscreen", .default = "0" }, .{ .name = "-topmost", .default = "0" }, .{ .name = "-type", .default = "" }, .{ .name = "-zoomed", .default = "0" } };
/// Tk 9.1 on Windows adds -appearance after -alpha; its error of an
/// unknown name lists the names sorted (`badAttr`).
const win32_attrs9 = [_]Attr{ .{ .name = "-alpha", .default = "1.0" }, .{ .name = "-appearance", .default = "auto" }, .{ .name = "-transparentcolor", .default = "" }, .{ .name = "-disabled", .default = "0" }, .{ .name = "-fullscreen", .default = "0" }, .{ .name = "-toolwindow", .default = "0" }, .{ .name = "-topmost", .default = "0" } };
const win32_attrs = [_]Attr{ .{ .name = "-alpha", .default = "1.0" }, .{ .name = "-transparentcolor", .default = "" }, .{ .name = "-disabled", .default = "0" }, .{ .name = "-fullscreen", .default = "0" }, .{ .name = "-toolwindow", .default = "0" }, .{ .name = "-topmost", .default = "0" } };
/// The attributes of Tk on macOS, in the order of WmAttributeNames of
/// macosx/tkMacOSXWm.c (Tk 8.6.16). Tk gives "unsupported" for -type and
/// ignores a value of it.
const aqua_attrs = [_]Attr{ .{ .name = "-alpha", .default = "1.0" }, .{ .name = "-fullscreen", .default = "0" }, .{ .name = "-modified", .default = "0" }, .{ .name = "-notify", .default = "0" }, .{ .name = "-titlepath", .default = "" }, .{ .name = "-topmost", .default = "0" }, .{ .name = "-transparent", .default = "0" }, .{ .name = "-type", .default = "unsupported" } };
/// The attributes of ztk on each system: a script names them, and the
/// listing leaves them out. `-zoomed` is the state of a backend with a
/// maximized window, also where Tk has no such attribute.
const ztk_attrs = [_]Attr{ .{ .name = "-orientation", .default = "any" }, .{ .name = "-zoom", .default = "1.0" }, .{ .name = "-zoomed", .default = "0" } };

fn tkAttrs(app: *App) []const Attr {
    const ws = windowingOf(app);
    return if (eq(ws, "win32")) (if (app.it.tcl9()) &win32_attrs9 else &win32_attrs) else if (eq(ws, "aqua")) &aqua_attrs else if (app.it.tcl9()) &x11_attrs9 else &x11_attrs;
}

/// The attribute of a name or of a unique prefix of one, as Tk takes it.
fn findAttr(app: *App, text: []const u8) ?Attr {
    var found: ?Attr = null;
    for ([_][]const Attr{ tkAttrs(app), &ztk_attrs }) |set| for (set) |at| {
        if (eq(at.name, text)) return at;
        if (text.len > 1 and std.mem.startsWith(u8, at.name, text)) {
            if (found) |f| if (!eq(f.name, at.name)) return null;
            found = at;
        }
    };
    return found;
}

fn badAttr(app: *App, name: []const u8) ztcl.Error {
    const it = app.it;
    var buf: std.ArrayListUnmanaged(u8) = .empty;
    const a = it.alloc();
    const set = tkAttrs(app);
    var sorted = try a.alloc([]const u8, set.len);
    for (set, 0..) |at, i| sorted[i] = at.name;
    if (set.ptr == &win32_attrs9) sort.stable([]const u8, sorted, {}, struct {
        fn lt(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.lessThan(u8, x, y);
        }
    }.lt);
    for (sorted, 0..) |name_i, i| {
        if (i > 0) try buf.appendSlice(a, if (i == sorted.len - 1) ", or " else ", ");
        try buf.appendSlice(a, name_i);
    }
    return it.fail("bad attribute \"{s}\": must be {s}", .{ name, buf.items });
}

fn attrValue(st: *const State, at: Attr) []const u8 {
    const v = st.prop(at.name);
    return if (v.len > 0) v else at.default;
}

/// The value of an attribute as Tk gives it: an int for 0 and 1, a
/// double for -alpha, and else text (ztk#2515).
fn attrNumber(it: *ztcl.Interp, stored: []const u8) ztcl.Error!Value {
    const text = try it.alloc().dupe(u8, stored);
    return kinds.intOf(text) orelse try kinds.doubleOf(it, text) orelse .{ .str = text };
}

/// `wm attributes window ?option? ?value option value ...?`: the
/// attributes of Tk for the windowing system (`tkAttrs`) and of ztk,
/// stored for the window. -alpha is from 0 to 1, and -transparentcolor
/// a color or empty.
fn attributes(app: *App, w: *Widget, st: *State, args: []const Value) ztcl.Error!Value {
    const it = app.it;
    const a = it.alloc();
    // The user can maximize a window with its title bar, so a backend
    // with the zoomed state gives the value of the window now.
    if (app.winOf(w)) |win| if (app.platform.windowZoomed(win)) |z| {
        st.setProp(app.gpa, "-zoomed", if (z) "1" else "0") catch return it.memError();
    };
    if (args.len == 0) {
        const set = tkAttrs(app);
        var out = try a.alloc(Value, set.len * 2);
        for (set, 0..) |at, i| {
            out[2 * i] = .{ .str = at.name };
            out[2 * i + 1] = try attrNumber(it, attrValue(st, at));
        }
        return ztcl.value.wrapList(a, out);
    }
    if (args.len == 1) {
        const k = try it.str(args[0]);
        const at = findAttr(app, k) orelse return badAttr(app, k);
        return attrNumber(it, attrValue(st, at));
    }
    if (args.len % 2 != 0) {
        if (isWin32(app) and it.tcl9()) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm attributes window ?-alpha ?double?? ?-appearance ?light|dark?? ?-transparentcolor ?color?? ?-disabled ?bool?? ?-fullscreen ?bool?? ?-toolwindow ?bool?? ?-topmost ?bool??\"", .{});
        if (isWin32(app)) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm attributes window ?-alpha ?double?? ?-transparentcolor ?color?? ?-disabled ?bool?? ?-fullscreen ?bool?? ?-toolwindow ?bool?? ?-topmost ?bool??\"", .{});
        return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm attributes window ?-option value ...?\"", .{});
    }
    var k: usize = 0;
    var state_changed = false;
    const full_was = options.parseBool(st.prop("-fullscreen")) orelse false;
    while (k < args.len) : (k += 2) {
        const name = try it.str(args[k]);
        const at = findAttr(app, name) orelse return badAttr(app, name);
        var v = try it.str(args[k + 1]);
        // Tk on macOS ignores a value of -type.
        if (eq(at.name, "-type") and eq(windowingOf(app), "aqua")) continue;
        if (eq(at.name, "-topmost") or eq(at.name, "-fullscreen") or eq(at.name, "-disabled") or eq(at.name, "-toolwindow") or eq(at.name, "-zoomed") or
            eq(at.name, "-modified") or eq(at.name, "-notify") or eq(at.name, "-transparent"))
        {
            const on = options.parseBool(v) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{v});
            // Tk on macOS gives these back as 1 or 0.
            if (eq(at.name, "-modified") or eq(at.name, "-notify") or eq(at.name, "-transparent")) v = if (on) "1" else "0";
            if (eq(at.name, "-topmost") or eq(at.name, "-fullscreen") or eq(at.name, "-zoomed")) state_changed = true;
            // Tk on Windows checks the window before it fills the screen.
            if (on and eq(at.name, "-fullscreen") and isWin32(app)) {
                if (options.parseBool(st.prop("overrideredirect")) orelse false)
                    return it.fail("can't set fullscreen attribute for \"{s}\": override-redirect flag is set", .{w.path});
                const screen = @import("cmds.zig").screenSize(app);
                if (st.maxsize_set and (st.maxsize.w < screen.w or st.maxsize.h < screen.h))
                    return it.fail("can't set fullscreen attribute for \"{s}\": max width/height is too small", .{w.path});
            }
        } else if (eq(at.name, "-alpha")) {
            // Tk keeps the value in the range of 0 to 1.
            const f = std.fmt.parseFloat(f64, std.mem.trim(u8, v, " ")) catch return it.fail("expected floating-point number but got \"{s}\"", .{v});
            if (std.math.isNan(f)) return it.fail("expected floating-point number but got \"{s}\"", .{v});
            v = try it.str(.{ .double = std.math.clamp(f, 0, 1) });
        } else if (eq(at.name, "-appearance")) {
            // Tk 9.1 takes a unique prefix of auto, light, or dark.
            var full: ?[]const u8 = null;
            for ([_][]const u8{ "auto", "dark", "light" }) |m| {
                if (v.len > 0 and std.mem.startsWith(u8, m, v)) full = m;
            }
            v = full orelse return it.fail("bad appearance \"{s}\": must be auto, dark, or light", .{v});
        } else if (eq(at.name, "-transparentcolor")) {
            if (v.len > 0 and geom.Color.parseTk(v) == null) return options.colorError(it, v);
        } else if (eq(at.name, "-orientation")) {
            // -orientation (a ztk addition): the orientation of the screen
            // that a phone keeps for the window.
            const o = std.meta.stringToEnum(plat.Orientation, v) orelse return it.fail("bad orientation \"{s}\": must be any, landscape, or portrait", .{v});
            if (app.winOf(w)) |win| app.platform.setOrientation(win, o);
        } else if (eq(at.name, "-zoom")) {
            // -zoom (a ztk addition): a factor of the density of the window,
            // from 0.25 to 8, that makes the content of the window larger.
            const f = std.fmt.parseFloat(f32, v) catch return it.fail("expected floating-point number but got \"{s}\"", .{v});
            if (!(f >= 0.25 and f <= 8)) return it.fail("bad zoom \"{s}\": must be from 0.25 to 8", .{v});
            if (app.winOf(w)) |win| {
                // The size of `wm geometry` is in pixels of the old zoom:
                // it keeps the size of the window on the screen, so the
                // layout does not clamp the old size to the screen before
                // the resize of the backend comes (ztk#2334).
                const old = std.fmt.parseFloat(f32, attrValue(st, at)) catch 1;
                if (st.geometry) |g| if (old > 0) {
                    const ratio = old / f;
                    st.geometry = .{ .w = @max(1, @as(i32, @intFromFloat(@round(@as(f32, @floatFromInt(g.w)) * ratio)))), .h = @max(1, @as(i32, @intFromFloat(@round(@as(f32, @floatFromInt(g.h)) * ratio)))) };
                };
                app.platform.setZoom(win, f);
            }
        }
        st.setProp(app.gpa, at.name, v) catch return it.memError();
    }
    if (state_changed) {
        const full_before = full_was;
        applyState(app, w, st);
        // A backend that resizes the window at once (Windows) sets the
        // size of its window before the resize event comes, and Tk
        // gives the new geometry right after `-fullscreen`
        // (wm-attributes-1.3.5).
        const full_now = options.parseBool(st.prop("-fullscreen")) orelse false;
        if (full_now != full_before and isWin32(app) and w.mapped) if (app.winOf(w)) |win| if (w.alive() and (win.size.w != w.geom.w or win.size.h != w.geom.h))
            app.handleEvent(.{ .resize = .{ .window = win, .size = win.size } });
    }
    return Value.empty;
}

/// The place of a toplevel on the screen: the place that the backend
/// gives, as after a move or a tile by the user, or the place of
/// `wm geometry +x+y` on a backend that does not know it. `client` is
/// the place of the client area, and else the place of the frame. A
/// position from the right or the bottom counts from that edge of the
/// screen.
/// True for a toplevel in a container: `toplevel -use`.
pub fn embedded(st: *const State) bool {
    return st.embed != null or st.embed_remote != null;
}

pub fn screenOrigin(app: *App, top: *Widget, client: bool) geom.Point {
    std.debug.assert(top.isToplevel());
    const st = app.wmOf(top);
    // An embedded toplevel is at the corner of its container.
    if (st.embed) |c| {
        var p: geom.Point = .{ .x = 0, .y = 0 };
        var x: ?*Widget = c;
        while (x) |w| : (x = w.parent) {
            if (w.isToplevel()) {
                const o = screenOrigin(w.app, w, true);
                return .{ .x = p.x +| o.x, .y = p.y +| o.y };
            }
            p.x +|= w.geom.x;
            p.y +|= w.geom.y;
        }
        return p;
    }
    if (app.winOf(top)) |win| if (app.platform.windowOrigin(win)) |p| return if (client) p.client else p.frame;
    var p = st.pos;
    if (st.corner[0] or st.corner[1]) {
        const scr = @import("cmds.zig").screenSize(app);
        if (st.corner[0]) p.x = scr.w -| top.geom.w -| p.x;
        if (st.corner[1]) p.y = scr.h -| top.geom.h -| p.y;
    }
    return p;
}

/// The place of a toplevel that `winfo x`, `winfo geometry`, and
/// `<Configure>` give. A toplevel is a child of the root window: its place
/// is on the screen, as in Tk with no reparenting window manager. On
/// Windows, it is the place of the frame.
pub fn placeOnScreen(app: *App, top: *Widget) geom.Point {
    if (app.wmOf(top).embed != null) return .{ .x = top.geom.x, .y = top.geom.y };
    return screenOrigin(app, top, !std.mem.eql(u8, windowingOf(app), "win32"));
}

/// The core keeps each place in the coordinates of the window of a
/// toplevel. A root coordinate of Tcl (`winfo rootx`, `%X`, `menu post`,
/// `winfo containing`) is on the screen: it is a place of the window plus
/// this offset, the place of the client area of the toplevel of `w`.
pub fn rootOffset(app: *App, w: *Widget) geom.Point {
    return screenOrigin(app, w.toplevel(), true);
}

/// Which coordinates of a position count from the right or the bottom:
/// those with a minus as their first sign (`-0`, also `-+5`).
fn cornerOf(text: []const u8) [2]bool {
    var out: [2]bool = .{ false, false };
    var n: usize = 0;
    var prev_sign = false;
    for (text) |ch| {
        const sign = ch == '+' or ch == '-';
        if (sign and !prev_sign) {
            if (n == 2) break;
            out[n] = ch == '-';
            n += 1;
        }
        prev_sign = sign;
    }
    return out;
}

/// Moves the window of a toplevel to the position of `wm geometry`. A
/// coordinate with a minus puts the right or the bottom edge of the frame
/// that far from the same edge of the screen, as in Tk. The frame grows
/// with the content and the menu bar, so `App.frame` places such a window
/// again after each layout. A backend that does not know the place of a
/// window (Wayland) gets only a position from the top left.
/// `wm geometry` gives a window whose menu bar wrapped its requested
/// size again in the next layout, as the geometry update of Tk does, also
/// for a wrap whose resize comes before that layout. A size that the user
/// gave stays.
pub fn refitAfterBar(w: *Widget, st: *State) void {
    st.geom_asked = true;
    if (!st.bar_resized) return;
    st.bar_resized = false;
    st.last_req = .{ .w = 0, .h = 0 };
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// A coordinate that counts from the right or the bottom keeps the
/// distance of the edge of the frame from the same edge of the screen:
/// 10 for `-10`, and -5 for `--5`.
fn distance(p: geom.Point, corner: [2]bool) geom.Point {
    return .{ .x = if (corner[0]) -p.x else p.x, .y = if (corner[1]) -p.y else p.y };
}

/// The two numbers of the position that `wm geometry` gives. A coordinate
/// that counts from the right or the bottom gives the distance of the
/// frame from that edge of the screen, as in Tk. A backend that does not
/// know the place of a window gives the numbers of the last `wm geometry`.
fn geometryPlace(app: *App, w: *Widget) geom.Point {
    const st = app.wmOf(w);
    const win = app.winOf(w) orelse return st.pos;
    const o = app.platform.windowOrigin(win) orelse return st.pos;
    var p = o.frame;
    if (st.corner[0] or st.corner[1]) {
        const side = o.client.x -| o.frame.x;
        const scr = @import("cmds.zig").screenSize(app);
        if (st.corner[0]) p.x = scr.w -| (w.geom.w +| 2 *| side) -| o.frame.x;
        if (st.corner[1]) p.y = scr.h -| (w.geom.h +| (o.client.y -| o.frame.y) +| side) -| o.frame.y;
    }
    return p;
}

pub fn placeWindow(app: *App, w: *Widget) void {
    const st = app.wmOf(w);
    const win = app.winOf(w) orelse return;
    if (win.guest != null) return;
    if (!st.corner[0] and !st.corner[1]) {
        app.platform.moveWindow(win, st.pos);
        return;
    }
    if (app.platform.vtable.placeCorner) |f| return f(app.platform.ptr, win, st.pos, st.corner);
    const o = app.platform.windowOrigin(win) orelse return;
    // The frame around the client area: the side border, the caption and
    // the menu bar above, and a bottom border as wide as the side one.
    const side = o.client.x -| o.frame.x;
    const fw = w.geom.w +| 2 *| side;
    const fh = w.geom.h +| (o.client.y -| o.frame.y) +| side;
    const scr = @import("cmds.zig").screenSize(app);
    var p = st.pos;
    if (st.corner[0]) p.x = scr.w -| fw -| st.pos.x;
    if (st.corner[1]) p.y = scr.h -| fh -| st.pos.y;
    if (p.x == o.frame.x and p.y == o.frame.y) return;
    app.platform.moveWindow(win, p);
}

/// Parses the position of a geometry: +x+y, -x-y, or a mix. A minus
/// counts from the right or the bottom (`cornerOf`).
fn parsePosition(text: []const u8) ?geom.Point {
    var vals: [2]i32 = .{ 0, 0 };
    var i: usize = 0;
    for (&vals) |*v| {
        if (i >= text.len or (text[i] != '+' and text[i] != '-')) return null;
        const neg = text[i] == '-';
        i += 1;
        // Tk accepts "+-10", a negative position from the left.
        var neg2 = false;
        if (i < text.len and (text[i] == '-' or text[i] == '+')) {
            neg2 = text[i] == '-';
            i += 1;
        }
        const start = i;
        while (i < text.len and text[i] >= '0' and text[i] <= '9') i += 1;
        if (i == start) return null;
        const n = std.fmt.parseInt(i32, text[start..i], 10) catch return null;
        v.* = if (neg != neg2) -n else n;
    }
    if (i != text.len) return null;
    return .{ .x = vals[0], .y = vals[1] };
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

const tk_names = "accessible, appdata, appname, busy, caret, documents, fontchooser, inactive, insets, scaling, touchscreen, useinputmethods, or windowingsystem";

/// The value of Tk for `tk windowingsystem` on the target of the build:
/// win32 on Windows, aqua on macOS, and x11 elsewhere. Tk has no value for
/// iOS, Android, or the web, and x11 is the one that a script of Tk treats
/// as the general case (ztk#867). `ztk::platform` gives the backend.
pub fn windowingSystem() []const u8 {
    return switch (@import("builtin").os.tag) {
        .windows => "win32",
        .macos => "aqua",
        else => "x11",
    };
}

/// The windowing system of the app for `tk windowingsystem`: the one of
/// `--windowingsystem`, else the one of the target (`windowingSystem`).
/// True on Windows with a backend that has no zoomed state, after `wm
/// state zoomed` or `wm attributes -zoomed 1`.
fn keptZoomed(app: *App, st: *State) bool {
    if (!isWin32(app) or app.platform.vtable.windowZoomed != null) return false;
    return options.parseBool(st.prop("-zoomed")) orelse false;
}

fn isWin32(app: *App) bool {
    return eq(windowingOf(app), "win32");
}

pub fn windowingOf(app: *App) []const u8 {
    if (app.ws_flag.on) {
        // Written or unset since the last answer: read it again, and set
        // the flag again (an unset can end its trace).
        app.windowing = null;
        app.ws_flag.on = false;
        ztcl.trace.removeFlag(app.it, ws_var, &app.ws_flag);
        ztcl.trace.addFlag(app.it, ws_var, &app.ws_flag) catch {};
    }
    if (app.windowing) |w| switch (w) {
        .x11 => return "x11",
        .win32 => return "win32",
        .aqua => return "aqua",
        .other => {},
    };
    const v = app.it.getVarQuiet(ws_var) catch null;
    const s = if (v) |x| (app.it.str(x) catch windowingSystem()) else windowingSystem();
    app.windowing = if (eq(s, "x11")) .x11 else if (eq(s, "win32")) .win32 else if (eq(s, "aqua")) .aqua else .other;
    return s;
}

const ws_var = "::ztk::priv::windowingsystem";

/// Sets the flag of a write or an unset of ::ztk::priv::windowingsystem,
/// so windowingOf keeps its answer until then. A flag runs no script, so
/// the interp still compacts.
pub fn watchWindowing(app: *App) ztcl.Error!void {
    try ztcl.trace.addFlag(app.it, ws_var, &app.ws_flag);
}

/// Takes the flag off, and forgets the answer: no write is seen until
/// watchWindowing.
pub fn unwatchWindowing(app: *App) void {
    ztcl.trace.removeFlag(app.it, ws_var, &app.ws_flag);
    app.windowing = null;
    app.ws_flag.on = false;
}

/// The operating system of the build for `ztk::platform os`: linux,
/// macos, windows, ios, android, or web. Another target gives the name of
/// its system, such as freebsd.
pub fn osName() []const u8 {
    const builtin = @import("builtin");
    if (builtin.cpu.arch.isWasm()) return "web";
    if (builtin.abi.isAndroid()) return "android";
    return switch (builtin.os.tag) {
        .linux => "linux",
        .macos => "macos",
        .windows => "windows",
        .ios => "ios",
        else => @tagName(builtin.os.tag),
    };
}

/// The shorter side of a phone screen is under this size in logical
/// pixels; a tablet has at least this size (600 dp of Android).
const tablet_min = 600;

/// The form of the device for `ztk::platform form`: desktop with no
/// touch screen, else phone or tablet by the shorter side of the screen.
/// The screen is the size of `--size` in the headless backend, else the
/// window of ".", which fills the screen of a phone.
pub fn formName(app: *App) []const u8 {
    if (!app.platform.touch) return "desktop";
    const size: geom.Size = app.screen_size orelse if (app.root) |r| .{ .w = r.geom.w, .h = r.geom.h } else return "phone";
    return if (@min(size.w, size.h) < tablet_min) "phone" else "tablet";
}

/// `ztk::platform ?os|form?`: the name of the backend of the app, the
/// operating system, or the form of the device.
pub fn cmdPlatform(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len == 1) {
        const n = app.platform.backendName();
        return .{ .str = if (n.len > 0) n else "headless" };
    }
    if (argv.len != 2) return it.wrongArgs("ztk::platform ?os|form?");
    const sub = try it.str(argv[1]);
    if (eq(sub, "os")) return .{ .str = osName() };
    if (eq(sub, "form")) return .{ .str = formName(app) };
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be form or os", .{sub});
}

/// `tk scaling ?number?` and `tk windowingsystem`.
pub fn cmdTk(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs("tk subcommand ?arg ...?");
    const sub = try it.str(argv[1]);
    if (eq(sub, "accessible")) return @import("a11y.zig").tkAccessible(it, argv);
    if (eq(sub, "windowingsystem")) {
        if (argv.len != 2) return it.wrongArgs("tk windowingsystem");
        return .{ .str = windowingSystem() };
    }
    if (eq(sub, "scaling")) {
        // `tk scaling ?-displayof window? ?factor?`: a factor out of the
        // range of a screen goes to the nearest end, as in wish.
        var rest = argv[2..];
        if (rest.len > 0 and eq(try it.str(rest[0]), "-displayof")) {
            if (rest.len < 2) return it.fail("value for \"-displayof\" missing", .{});
            const path = try it.str(rest[1]);
            if (app.find(path) == null) return options.badWindow(it, path);
            rest = rest[2..];
        }
        if (rest.len == 0) return .{ .double = app.scaling };
        if (rest.len != 1) return it.wrongArgs("tk scaling ?-displayof window? ?factor?");
        if (it.is_safe) return it.fail("setting the scaling not accessible in a safe interpreter", .{});
        const text = try it.str(rest[0]);
        const v = std.fmt.parseFloat(f64, text) catch return it.fail("expected floating-point number but got \"{s}\"", .{text});
        if (std.math.isNan(v)) return it.fail("expected floating-point number but got \"{s}\"", .{text});
        app.scaling = std.math.clamp(v, 0.01, 100);
        app.styles.generation +%= 1;
        if (app.root) |r| r.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
        return Value.empty;
    }
    if (eq(sub, "appdata")) {
        // `tk appdata`: the folder of the backend for the data of the app,
        // as the file commands name it. In the jail of a root folder, such
        // as the folder of an app of `ztk bundle` on a phone, that is the
        // path from the root.
        if (argv.len != 2) return it.wrongArgs("tk appdata");
        // A sandboxed app has no folder of the host.
        if (app.sandboxed) return Value.empty;
        const dir = if (app.platform.app_data.len > 0) app.platform.app_data else app.desktop_data;
        if (dir.len == 0) return Value.empty;
        return .{ .str = try @import("scriptpaths.zig").toScript(it, dir) };
    }
    if (eq(sub, "documents")) {
        // `tk documents`: the documents folder of the user, as the file
        // commands name it. In the jail of a root folder, a folder out of
        // the root gives an empty string: the file commands cannot reach it.
        if (argv.len != 2) return it.wrongArgs("tk documents");
        if (app.sandboxed) return Value.empty;
        const dir = if (app.platform.documents.len > 0) app.platform.documents else app.desktop_documents;
        if (dir.len == 0) return Value.empty;
        // A root in memory (the web build) has no host path: the folder
        // of the backend is a path of the script.
        if (app.platform.documents.len > 0 and !it.fs.host and it.fs.fd >= 0 and it.fs.path.len == 0) return .{ .str = dir };
        const sp = @import("scriptpaths.zig");
        if (!sp.reaches(it, dir)) return Value.empty;
        return .{ .str = try sp.toScript(it, dir) };
    }
    if (eq(sub, "touchscreen")) {
        // `tk touchscreen`: 1 when the backend has a touch screen.
        if (argv.len != 2) return it.wrongArgs("tk touchscreen");
        return .{ .int = @intFromBool(app.platform.touch) };
    }
    if (eq(sub, "insets")) {
        // `tk insets ?window?`: the parts of a toplevel under the bars of
        // the system and the soft keyboard, from its last `insets` event.
        if (argv.len > 3) return it.wrongArgs("tk insets ?window?");
        const path = if (argv.len == 3) try it.str(argv[2]) else ".";
        const w = app.find(path) orelse return options.badWindow(it, path);
        if (!w.isToplevel()) return it.fail("window \"{s}\" isn't a top-level window", .{path});
        const st = app.wmOf(w);
        const text = try std.fmt.allocPrint(it.alloc(), "top {d} left {d} bottom {d} right {d} keyboard {d}", .{ st.insets.top, st.insets.left, st.insets.bottom, st.insets.right, st.keyboard });
        return .{ .str = text };
    }
    return it.fail("unknown or ambiguous subcommand \"{s}\": must be " ++ tk_names, .{sub});
}

test "wm: geometry parse" {
    try std.testing.expectEqual(@as(i32, 300), parseGeometry("300x200").?.w);
    try std.testing.expectEqual(@as(i32, 200), parseGeometry("300x200+10+20").?.h);
    try std.testing.expect(parseGeometry("bogus") == null);
    try std.testing.expect(parseGeometry("300x200+1") == null);
}

/// `wm manage WIDGET`: a frame, a labelframe, or a toplevel of `wm
/// forget` leaves the manager of its parent and gets a window, with its
/// path name and its children, as in Tk 8.6. Each mapped widget below it
/// unmaps, then maps in the window: the layout of the next frame sends
/// <Unmap>, <Configure>, and <Map>. A toplevel is left as it is.
fn manage(app: *App, it: *ztcl.Interp, w: *Widget) ztcl.Error!Value {
    if (w.isToplevel() or w.parent == null) return Value.empty;
    const cmd = w.class.command;
    if (!eq(cmd, "frame") and !eq(cmd, "labelframe") and !eq(cmd, "toplevel"))
        return it.fail("window \"{s}\" is not manageable: must be a frame, labelframe or toplevel", .{w.path});
    if (w.manager) |m| m.forget(w);
    if (w.parent) |p| p.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    unmapTree(w);
    // The <Unmap> events go out now: the window maps the widgets again
    // before the next report.
    app.reportGeometry(w);
    // An <Unmap> binding can destroy the widget, or manage it itself.
    if (!w.alive() or w.isToplevel()) return Value.empty;
    w.wm_top = true;
    toplevel.openWindow(w) catch {
        w.wm_top = if (w.class.is_toplevel) false else null;
        return it.fail("wm manage: the window of \"{s}\" cannot be made", .{w.path});
    };
    // A widget in a new toplevel gets the style of its new place.
    w.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
    app.requestFrame();
    return Value.empty;
}

/// `wm forget WIDGET`: a toplevel other than "." loses its window and is a
/// frame of its parent, unmapped until `pack`, `grid`, or `place` places
/// it. Its options, its `-menu` too, stay. Another widget is left as it is.
fn forget(app: *App, w: *Widget) ztcl.Error!Value {
    if (!w.isToplevel() or w.parent == null) return Value.empty;
    toplevel.closeWindow(w);
    w.wm_top = if (w.class.is_toplevel) false else null;
    unmapTree(w);
    w.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
    if (w.parent) |p| p.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    app.requestFrame();
    return Value.empty;
}

/// The least and the largest size of the toplevel in pixels, with no
/// title bar: the sizes of `wm minsize` and `wm maxsize`, in units of
/// `wm grid` for a gridded window. With no `wm minsize` the least size is
/// 1x1, and with no `wm maxsize` the largest is the size of the screen.
pub fn sizeLimits(app: *App, top: *Widget) [2]geom.Size {
    const st = app.wmOf(top);
    var lo: geom.Size = if (st.minsize_set) st.minsize else .{ .w = 1, .h = 1 };
    var hi: geom.Size = if (st.maxsize_set) st.maxsize else @import("cmds.zig").screenSize(app);
    if (gridProp(st)) |g| {
        if (st.minsize_set) lo = unitsToPixels(top, g, lo);
        if (st.maxsize_set) hi = unitsToPixels(top, g, hi);
    }
    lo = .{ .w = @max(lo.w, 1), .h = @max(lo.h, 1) };
    return .{ lo, .{ .w = @max(hi.w, lo.w), .h = @max(hi.h, lo.h) } };
}

/// A size clamped to the limits of `sizeLimits`.
pub fn clampSize(s: geom.Size, lim: [2]geom.Size) geom.Size {
    return .{ .w = std.math.clamp(s.w, lim[0].w, lim[1].w), .h = std.math.clamp(s.h, lim[0].h, lim[1].h) };
}

/// The four numbers of `wm grid`, or null with no grid.
fn gridProp(st: *const State) ?[4]i32 {
    var it = std.mem.tokenizeAny(u8, st.prop("grid"), " \t");
    var g: [4]i32 = undefined;
    for (&g) |*slot| slot.* = std.fmt.parseInt(i32, it.next() orelse return null, 10) catch return null;
    if (it.next() != null or g[2] <= 0 or g[3] <= 0) return null;
    return g;
}

/// A size in units of the grid G as pixels: the requested size is BASE
/// units, and each unit more is one increment more.
fn unitsToPixels(top: *const Widget, g: [4]i32, u: geom.Size) geom.Size {
    return .{
        .w = top.req.w +| (std.math.clamp(u.w, 0, app_mod.max_window) - g[0]) *| g[2],
        .h = top.req.h +| (std.math.clamp(u.h, 0, app_mod.max_window) - g[1]) *| g[3],
    };
}

/// Puts the toplevel on top of the stacking order of the display, or at
/// the bottom.
/// A raise puts the transients of the window above it too, as a window
/// manager of X11 does.
pub fn restackTop(app: *App, w: *Widget, up: bool) void {
    raiseTree(app, w, up, 0);
}

/// Puts a toplevel just above or just below another one in the stacking
/// order (`raise W OTHER`, `lower W OTHER`): the toplevels get new places
/// in their order now, with W next to OTHER.
pub fn restackNextTo(app: *App, w: *Widget, other: *Widget, up: bool) !void {
    if (w == other) return;
    var list: std.ArrayListUnmanaged(*Widget) = .empty;
    defer list.deinit(app.gpa);
    if (app.root) |r| if (r.alive() and r != w) try list.append(app.gpa, r);
    for (app.tops.items) |t| if (t.alive() and t != w) try list.append(app.gpa, t);
    sort.stable(*Widget, list.items, app, stackLess);
    const k = std.mem.indexOfScalar(*Widget, list.items, other) orelse return restackTop(app, w, up);
    try list.insert(app.gpa, if (up) k + 1 else k, w);
    const over = stackKey(app, other)[0] == 1;
    for (list.items) |t| {
        app.hub.stack_count += 1;
        const st = app.wmOf(t);
        st.stack = app.hub.stack_count;
        // W goes into the band of OTHER: above the windows with
        // override-redirect or among them.
        if (t == w) st.lowered = !over;
    }
}

fn raiseTree(app: *App, w: *Widget, up: bool, depth: u32) void {
    app.restack(w, up);
    if (!up or depth > 32) return;
    for (app.tops.items) |t| {
        if (t != w and t.alive() and masterOf(app, t) == w) raiseTree(app, t, true, depth + 1);
    }
}

/// True when the toplevel is on the screen: mapped, and not withdrawn or
/// iconic.
fn onScreen(app: *App, w: *Widget) bool {
    return w.alive() and w.mapped and app.wmOf(w).map_seen and !app.wmOf(w).withdrawn and !iconicNow(app, w);
}

/// The place of the toplevel in the stacking order: a window with
/// override-redirect is above the others, as on X11, until a `lower`.
fn stackKey(app: *App, w: *Widget) struct { i64, i64 } {
    const st = app.wmOf(w);
    // On X11 a window that the window manager does not manage stays above
    // the managed ones; on macOS and Windows a raise of a normal toplevel
    // puts it above one (wm-stackorder-5.2 and 5.2.1 of Tk).
    const over = !st.lowered and eq(windowingOf(app), "x11") and (options.parseBool(st.prop("overrideredirect")) orelse false);
    return .{ @intFromBool(over), st.stack };
}

/// `stackLess` for two toplevels of any apps of the hub.
pub fn stackLessAny(x: *Widget, y: *Widget) bool {
    const kx = stackKey(x.app, x);
    const ky = stackKey(y.app, y);
    return if (kx[0] != ky[0]) kx[0] < ky[0] else kx[1] < ky[1];
}

pub fn stackLess(app: *App, x: *Widget, y: *Widget) bool {
    const kx = stackKey(app, x);
    const ky = stackKey(app, y);
    return if (kx[0] != ky[0]) kx[0] < ky[0] else kx[1] < ky[1];
}

/// `wm stackorder window ?isabove|isbelow window?`: the toplevels on the
/// screen that are the window or below it in the tree, from the bottom of
/// the stacking order, or 1 when the window is above or below the other.
fn stackorder(app: *App, it: *ztcl.Interp, w: *Widget, args: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    if (args.len != 0 and args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"wm stackorder window ?isabove|isbelow window?\"", .{});
    if (args.len == 2) {
        const op = try it.str(args[0]);
        const above = op.len > 0 and std.mem.startsWith(u8, "isabove", op);
        const below = op.len > 0 and std.mem.startsWith(u8, "isbelow", op);
        if (above and below) return it.fail("ambiguous argument \"{s}\": must be isabove or isbelow", .{op});
        if (!above and !below) return it.fail("bad argument \"{s}\": must be isabove or isbelow", .{op});
        const p = try it.str(args[1]);
        const other = app.find(p) orelse return options.badWindow(it, p);
        if (!other.isToplevel()) return it.fail("window \"{s}\" isn't a top-level window", .{p});
        if (!onScreen(app, w)) return it.fail("window \"{s}\" isn't mapped", .{w.path});
        if (!onScreen(app, other)) return it.fail("window \"{s}\" isn't mapped", .{p});
        const less = stackLess(app, w, other);
        return .{ .int = @intFromBool(if (above) !less and w != other else less) };
    }
    var list: std.ArrayListUnmanaged(*Widget) = .empty;
    if (app.root) |r| if (inTree(w, r) and onScreen(app, r)) try list.append(a, r);
    // An embedded toplevel is a window in its container. The stacking
    // order lists only the toplevels of the screen.
    for (app.tops.items) |t| if (inTree(w, t) and onScreen(app, t) and !embedded(app.wmOf(t))) try list.append(a, t);
    sort.stable(*Widget, list.items, app, stackLess);
    const out = try a.alloc(Value, list.items.len);
    for (list.items, out) |t, *v| v.* = .{ .str = try a.dupe(u8, t.path) };
    return ztcl.value.wrapList(a, out);
}

/// True when `t` is `w` or below it in the tree of windows.
fn inTree(w: *const Widget, t: *const Widget) bool {
    var x: ?*const Widget = t;
    while (x) |y| : (x = y.parent) if (y == w) return true;
    return false;
}

/// Clears the mapped flag of a widget and of each widget below it in the
/// same toplevel. The managers map them again at their next layout.
fn unmapTree(w: *Widget) void {
    w.mapped = false;
    w.dirty.layout = true;
    for (w.children.items) |c| if (!c.isToplevel()) unmapTree(c);
}

/// A word of a typed argument of a call of the native API.
fn wordOf(v: anytype) ztcl.Error!Value {
    const T = @TypeOf(v);
    if (T == []const u8) return .{ .str = v };
    if (T == *Widget) return .{ .str = v.path };
    return switch (@typeInfo(T)) {
        .int => .{ .int = v },
        .bool => .{ .int = @intFromBool(v) },
        .float => .{ .double = v },
        else => @compileError("wmCall: no word for " ++ @typeName(T)),
    };
}

/// The typed function `f` of `wm NAME` with the argument types `Args` after
/// the window, and the result type `R`: the core of a call of the native
/// API (src/api/calls.zig), with no lookup of the command or of the name
/// of the subcommand.
pub fn wmCall(comptime name: []const u8, comptime Args: []const type, comptime R: type) type {
    const S = struct {
        fn run(w: *Widget, words: []const Value) ztcl.Error!R {
            const v = try wmOn(w, name, words);
            const it = w.app.it;
            return switch (R) {
                void => {},
                []const u8 => it.str(v),
                i64 => it.int(v),
                bool => (try it.int(v)) != 0,
                else => @compileError("wmCall: no result " ++ @typeName(R)),
            };
        }
    };
    return switch (Args.len) {
        0 => struct {
            pub fn f(w: *Widget) ztcl.Error!R {
                return S.run(w, &.{});
            }
        },
        1 => struct {
            pub fn f(w: *Widget, a: Args[0]) ztcl.Error!R {
                return S.run(w, &.{try wordOf(a)});
            }
        },
        2 => struct {
            pub fn f(w: *Widget, a: Args[0], b: Args[1]) ztcl.Error!R {
                return S.run(w, &.{ try wordOf(a), try wordOf(b) });
            }
        },
        4 => struct {
            pub fn f(w: *Widget, a: Args[0], b: Args[1], c: Args[2], d: Args[3]) ztcl.Error!R {
                return S.run(w, &.{ try wordOf(a), try wordOf(b), try wordOf(c), try wordOf(d) });
            }
        },
        else => @compileError("wmCall: no template for the count of arguments"),
    };
}
