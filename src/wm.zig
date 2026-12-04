//! The `wm` command for `.`, the `tk` command, and the window manager
//! state of the App. Each `wm` subcommand accepts `.` or a widget of
//! `toplevel`, and gives an error for another widget. A size that the script sets with `wm geometry` stops the
//! automatic window size from the layout. A `close` event runs the script
//! of `wm protocol . WM_DELETE_WINDOW`, or deletes `.`.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const plat = @import("platform/platform.zig");
const options = @import("options.zig");
const app_mod = @import("app.zig");
const App = app_mod.App;
const Value = ztcl.Value;
const Widget = @import("widget.zig").Widget;

pub const State = struct {
    title: []u8 = &.{},
    /// The size that the script set, or null.
    geometry: ?geom.Size = null,
    minsize: geom.Size = .{ .w = 1, .h = 1 },
    maxsize: geom.Size = default_maxsize,
    resizable: [2]bool = .{ true, true },
    /// The script of WM_DELETE_WINDOW, owned.
    delete_script: ?[]u8 = null,
    withdrawn: bool = false,
    /// The requested size of `.` at the last window size request.
    last_req: geom.Size = .{},
    /// The last size that the toplevel asked for, as Tk keeps it: 200
    /// by 200 at first, then its -width and -height, or the size of its
    /// content while the content sets it (`requested`).
    requested: geom.Size = .{ .w = 200, .h = 200 },
    /// The -width and -height of the toplevel at the last `requested`.
    own_req: geom.Size = .{},
    /// The requested size changed with no content to set it, or
    /// `wm geometry WINDOW {}` asked for it again: the window takes it
    /// at the next layout (`App.fitTop`).
    req_new: bool = false,
    /// The width signature of the style set at the last layout
    /// (`StyleSet.widthSignature`): a change restyles the window.
    media_sig: ?u64 = null,
    /// On a phone: the backend heard that the background of the window
    /// is dark, for the icons of the system bars over it.
    bars_dark: ?bool = null,
    /// The position of `wm geometry +x+y`, which `wm geometry` gives back.
    pos: geom.Point = .{},
    iconic: bool = false,
    /// The last widget with the focus in this toplevel, while the keyboard
    /// is in the window of another toplevel (focus.zig).
    focus_last: ?*@import("widget.zig").Widget = null,
    /// The insets of the last `insets` event of the window (`tk insets`).
    insets: geom.Insets = .{},
    keyboard: i32 = 0,
    /// The title bar that the core draws (`titlebar.zig`).
    titlebar: @import("titlebar.zig").State = .{},
    /// The values of the subcommands that the window manager of ztk
    /// stores and gives back but does not use: iconname, group,
    /// transient, attributes, and the others. The keys are static, and
    /// the values are owned.
    props: std.StringArrayHashMapUnmanaged([]u8) = .empty,
    /// The protocols of `wm protocol`, the last one set first. The names
    /// and the scripts are owned. WM_DELETE_WINDOW is also in
    /// `delete_script`.
    protocols: std.ArrayListUnmanaged(Protocol) = .empty,

    pub const Protocol = struct { name: []u8, script: []u8 };

    pub fn deinit(s: *State, gpa: std.mem.Allocator) void {
        gpa.free(s.title);
        if (s.delete_script) |d| gpa.free(d);
        for (s.protocols.items) |p| {
            gpa.free(p.name);
            gpa.free(p.script);
        }
        s.protocols.deinit(gpa);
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
fn sizeText(a: std.mem.Allocator, w: i32, h: i32) ![]const u8 {
    return std.fmt.allocPrint(a, "{d} {d}", .{ w, h });
}

/// A geometry of `wm geometry`: an optional `=`, an optional size `WxH`,
/// and an optional position of two parts, each `+` or `-` and a number
/// that may have its own `-`, as Tk reads it. A minus counts from the
/// right or the bottom; ztk keeps the number as given.
const GeometrySpec = struct { size: ?geom.Size = null, pos: ?geom.Point = null };

fn parseGeometry(text: []const u8) ?GeometrySpec {
    var out: GeometrySpec = .{};
    var i: usize = 0;
    if (i < text.len and text[i] == '=') i += 1;
    if (i < text.len and std.ascii.isDigit(text[i])) {
        const wd = digits(text, &i) orelse return null;
        if (i >= text.len or text[i] != 'x') return null;
        i += 1;
        if (i >= text.len or !std.ascii.isDigit(text[i])) return null;
        const ht = digits(text, &i) orelse return null;
        out.size = .{ .w = wd, .h = ht };
    }
    if (i < text.len) {
        var vals: [2]i32 = undefined;
        for (&vals) |*v| {
            if (i >= text.len or (text[i] != '+' and text[i] != '-')) return null;
            const neg = text[i] == '-';
            i += 1;
            // Tk accepts "+-10", a negative position from the left.
            const neg2 = i < text.len and text[i] == '-';
            if (neg2) i += 1;
            if (i >= text.len or !std.ascii.isDigit(text[i])) return null;
            const n = digits(text, &i) orelse return null;
            v.* = if (neg != neg2) -n else n;
        }
        if (i != text.len) return null;
        out.pos = .{ .x = vals[0], .y = vals[1] };
    }
    if (out.size == null and out.pos == null) return null;
    return out;
}

/// The number at `i.*`, limited to the range of i32.
fn digits(text: []const u8, i: *usize) ?i32 {
    const start = i.*;
    while (i.* < text.len and std.ascii.isDigit(text[i.*])) i.* += 1;
    const n = std.fmt.parseInt(i64, text[start..i.*], 10) catch return std.math.maxInt(i32);
    return @intCast(@min(n, std.math.maxInt(i32)));
}

/// The grid of a toplevel: the base counts and the increments. The
/// value of `wm grid` has priority, and then the grid of a text or a
/// listbox with -setgrid 1. Null when the toplevel has no grid.
/// The grid of the first text or listbox of the toplevel with
/// `-setgrid 1`, in the order of a walk by levels of the tree, as
/// `::ztk::priv::wmgrid` gives it. The walk is in Zig, so a `wm` call on a
/// window with many widgets runs a script only for each text and listbox.
fn setGridOf(app: *App, it: *ztcl.Interp, top: *Widget) ztcl.Error!Value {
    var todo: std.ArrayListUnmanaged(*Widget) = .empty;
    defer todo.deinit(app.gpa);
    todo.appendSlice(app.gpa, top.children.items) catch return Value.empty;
    var i: usize = 0;
    while (i < todo.items.len) : (i += 1) {
        const w = todo.items[i];
        if (w.isToplevel()) continue;
        todo.appendSlice(app.gpa, w.children.items) catch return Value.empty;
        const cls = w.tk_class;
        if (!std.mem.eql(u8, cls, "Text") and !std.mem.eql(u8, cls, "Listbox")) continue;
        const words = [_]Value{ .{ .str = "::ztk::priv::wmgrid" }, .{ .str = w.path } };
        const v = try it.eval(try it.str(try ztcl.value.newList(it.alloc(), &words)));
        if ((try it.str(v)).len > 0) return v;
    }
    return Value.empty;
}

fn gridOf(app: *App, it: *ztcl.Interp, top: *Widget) ztcl.Error!?[4]i32 {
    var v: Value = .{ .str = app.wmOf(top).prop("grid") };
    if (v.str.len == 0) v = try setGridOf(app, it, top);
    const parts = try it.list(v);
    if (parts.len != 4) return null;
    var g: [4]i32 = undefined;
    for (parts, &g) |part, *slot| slot.* = std.fmt.parseInt(i32, try it.str(part), 10) catch return null;
    if (g[2] <= 0 or g[3] <= 0) return null;
    return g;
}

/// `wm option window ?arg ...?`, with the checks, the messages, and the
/// error codes of wish 8.6.16 on X11. The values that ztk does not use
/// are kept and given back in the form of wish.
pub fn cmdWm(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 3) return it.wrongArgs("wm option window ?arg ...?");
    const which = try options.lookup(it, "option", &names, try it.str(argv[1]), .prefix);
    const path = try it.str(argv[2]);
    const w = app.find(path) orelse return options.badWindow(it, path);
    if (!w.isToplevel()) return options.failCode(it, "TK LOOKUP TOPLEVEL", path, "window \"{s}\" isn't a top-level window", .{path});
    const name = names[which];
    const args = argv[3..];
    const a = it.alloc();
    const st = app.wmOf(w);
    if (eq(name, "title")) {
        // The title is copied: the widget can go away while the value lives.
        if (args.len == 0) return .{ .str = try a.dupe(u8, if (st.title.len > 0) st.title else if (w == app.root) app.app_name else w.name()) };
        if (args.len > 1) return it.wrongArgs("wm title window ?newTitle?");
        const t = try it.str(args[0]);
        const copy = try app.gpa.dupe(u8, t);
        app.gpa.free(st.title);
        st.title = copy;
        if (app.winOf(w)) |win| app.platform.vtable.setTitle(app.platform.ptr, win, copy);
        // A drawn title bar shows the title.
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        return Value.empty;
    }
    if (eq(name, "geometry")) {
        if (args.len > 1) return it.wrongArgs("wm geometry window ?newGeometry?");
        // With a grid, the size is in grid units, as in Tk: the base
        // count is the requested size of the toplevel, and one unit more
        // is one increment more.
        const grid = try gridOf(app, it, w);
        if (grid != null) {
            app.ensureStyle(w);
            @import("layout.zig").measureNow(w);
        }
        if (args.len == 0) {
            // The title bar that the core draws is outside the size, as a frame of the system is.
            var size: geom.Size = .{ .w = w.geom.w, .h = w.geom.h - @import("titlebar.zig").height(w) };
            if (grid) |g| size = .{ .w = g[0] + @divTrunc(size.w - w.req.w, g[2]), .h = g[1] + @divTrunc(size.h - w.req.h, g[3]) };
            return .{ .str = try std.fmt.allocPrint(a, "{d}x{d}+{d}+{d}", .{ size.w, size.h, st.pos.x, st.pos.y }) };
        }
        const text = try it.str(args[0]);
        if (text.len == 0) {
            st.geometry = null;
            // The next layout gives the window its requested size again.
            st.last_req = .{ .w = 0, .h = 0 };
            st.req_new = true;
            w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            return Value.empty;
        }
        const spec = parseGeometry(text) orelse
            return options.failCode(it, "TK VALUE GEOMETRY", null, "bad geometry specifier \"{s}\"", .{text});
        // A position alone, such as +300+300, moves the window and
        // keeps its size.
        if (spec.pos) |p| st.pos = p;
        var size = spec.size orelse return Value.empty;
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
        if (args.len == 0) {
            // The default maximum is the screen less 15 by 30 pixels, as
            // Tk on X11 gives it.
            if (!is_min and std.meta.eql(cur.*, default_maxsize)) {
                const s = app.screenSize();
                return .{ .str = try sizeText(a, s.w - 15, s.h - 30) };
            }
            return .{ .str = try sizeText(a, cur.w, cur.h) };
        }
        if (args.len != 2) return if (is_min) it.wrongArgs("wm minsize window ?width height?") else it.wrongArgs("wm maxsize window ?width height?");
        const wd = clampInt(try options.intArg(it, args[0]));
        const ht = clampInt(try options.intArg(it, args[1]));
        // A maximum size that is not above 0 is the default, as in Tk.
        cur.* = if (!is_min and (wd <= 0 or ht <= 0)) default_maxsize else .{ .w = wd, .h = ht };
        if (is_min) if (app.winOf(w)) |win| app.platform.vtable.setMinSize(app.platform.ptr, win, cur.*);
        w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        return Value.empty;
    }
    if (eq(name, "resizable")) {
        if (args.len == 0) return .{ .str = try std.fmt.allocPrint(a, "{d} {d}", .{ @intFromBool(st.resizable[0]), @intFromBool(st.resizable[1]) }) };
        if (args.len != 2) return it.wrongArgs("wm resizable window ?width height?");
        const x = try options.boolArg(it, args[0]);
        const y = try options.boolArg(it, args[1]);
        st.resizable = .{ x, y };
        // A drawn title bar has the maximize button only for a resizable window.
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        return Value.empty;
    }
    if (eq(name, "protocol")) return protocol(app, st, args);
    if (eq(name, "withdraw") or eq(name, "deiconify") or eq(name, "iconify")) {
        if (args.len != 0) return if (eq(name, "withdraw")) it.wrongArgs("wm withdraw window") else if (eq(name, "deiconify")) it.wrongArgs("wm deiconify window") else it.wrongArgs("wm iconify window");
        if (try iconFor(app, w)) |owner|
            return options.failCode(it, "TK WM ICON", null, "can't {s} {s}: it is an icon for {s}", .{ name, path, owner.path });
        if (eq(name, "iconify")) {
            if (eq(st.prop("overrideredirect"), "1")) return overrideIconify(it, path);
            st.iconic = true;
            return Value.empty;
        }
        st.withdrawn = eq(name, "withdraw");
        if (!st.withdrawn) st.iconic = false;
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        return Value.empty;
    }
    if (eq(name, "state")) {
        if (args.len > 1) return it.wrongArgs("wm state window ?state?");
        if (args.len == 0) {
            if (try iconFor(app, w) != null) return .{ .str = "icon" };
            return .{ .str = if (st.withdrawn) "withdrawn" else if (st.iconic) "iconic" else if (isZoomed(app, w)) "zoomed" else "normal" };
        }
        if (try iconFor(app, w)) |owner|
            return options.failCode(it, "TK WM ICON", null, "can't change state of {s}: it is an icon for {s}", .{ path, owner.path });
        // zoomed is a state of Tk on Windows and macOS, which ztk has
        // on each backend.
        const k = try options.lookup(it, "argument", &.{ "normal", "iconic", "withdrawn", "zoomed" }, try it.str(args[0]), .prefix);
        // The headless and direct backends have no icons: an iconic or
        // zoomed window stays on the screen, and `wm state` gives the state.
        // A backend with the zoomed state maximizes the window, or puts
        // it back for `normal`.
        if ((k == 0 or k == 3) and app.platform.vtable.windowZoomed != null) {
            st.setProp(app.gpa, "-zoomed", if (k == 3) "1" else "0") catch return it.memError();
            applyState(app, w, st);
        }
        if (k == 1 and eq(st.prop("overrideredirect"), "1")) return overrideIconify(it, path);
        st.iconic = k == 1;
        if (k != 1) st.withdrawn = k == 2;
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        return Value.empty;
    }
    if (eq(name, "stackorder")) return stackorder(app, w, args);
    if (eq(name, "frame")) {
        if (args.len != 0) return it.wrongArgs("wm frame window");
        return .{ .str = try std.fmt.allocPrint(a, "0x{x:0>8}", .{w.windowId()}) };
    }
    if (eq(name, "manage") or eq(name, "forget")) return Value.empty;
    if (eq(name, "attributes")) return attributes(app, w, st, args);
    if (eq(name, "overrideredirect")) {
        if (args.len == 0) return .{ .int = @intFromBool(eq(st.prop("overrideredirect"), "1")) };
        if (args.len > 1) return it.wrongArgs("wm overrideredirect window ?boolean?");
        const b = try options.boolArg(it, args[0]);
        try st.setProp(app.gpa, "overrideredirect", if (b) "1" else "0");
        // A window with override-redirect has no drawn title bar.
        w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        return Value.empty;
    }
    if (eq(name, "focusmodel")) {
        if (args.len == 0) return .{ .str = try a.dupe(u8, if (st.prop("focusmodel").len > 0) st.prop("focusmodel") else "passive") };
        if (args.len > 1) return it.wrongArgs("wm focusmodel window ?active|passive?");
        const models = [_][]const u8{ "active", "passive" };
        try st.setProp(app.gpa, "focusmodel", models[try options.lookup(it, "argument", &models, try it.str(args[0]), .prefix)]);
        return Value.empty;
    }
    if (eq(name, "positionfrom") or eq(name, "sizefrom")) {
        if (args.len == 0) return .{ .str = try a.dupe(u8, st.prop(name)) };
        if (args.len > 1) return if (eq(name, "sizefrom")) it.wrongArgs("wm sizefrom window ?user|program?") else it.wrongArgs("wm positionfrom window ?user/program?");
        const t = try it.str(args[0]);
        const from = [_][]const u8{ "program", "user" };
        try st.setProp(app.gpa, name, if (t.len == 0) "" else from[try options.lookup(it, "argument", &from, t, .prefix)]);
        return Value.empty;
    }
    if (eq(name, "transient")) {
        if (args.len == 0) return .{ .str = try a.dupe(u8, st.prop("transient")) };
        if (args.len > 1) return it.wrongArgs("wm transient window ?master?");
        const t = try it.str(args[0]);
        if (t.len == 0) {
            try st.setProp(app.gpa, "transient", "");
            return Value.empty;
        }
        const m = (app.find(t) orelse return options.badWindow(it, t)).toplevel();
        // The chain of masters must not come back to the window.
        var x: ?*Widget = m;
        var n: usize = 0;
        while (x) |y| : (n += 1) {
            if (y == w or n > app.tops.items.len) return options.failCode(it, "TK WM TRANSIENT SELF", null, "setting \"{s}\" as master creates a transient/master cycle", .{m.path});
            const next = app.wmOf(y).prop("transient");
            x = if (next.len > 0) app.find(next) else null;
        }
        try st.setProp(app.gpa, "transient", m.path);
        return Value.empty;
    }
    if (eq(name, "group") or eq(name, "iconwindow")) {
        const key: []const u8 = if (eq(name, "group")) "group" else "iconwindow";
        if (args.len == 0) return .{ .str = try a.dupe(u8, st.prop(key)) };
        if (args.len > 1) return if (eq(name, "group")) it.wrongArgs("wm group window ?pathName?") else it.wrongArgs("wm iconwindow window ?pathName?");
        const t = try it.str(args[0]);
        const target = if (t.len == 0) null else app.find(t) orelse return options.badWindow(it, t);
        if (eq(name, "iconwindow")) {
            if (target) |icon| if (!icon.isToplevel())
                return options.failCode(it, "TK WM ICONWINDOW INNER", null, "can't use {s} as icon window: not at top level", .{t});
            // The old icon window is withdrawn. The new one leaves the
            // screen and gives the state `icon`, as in Tk.
            const old = st.prop("iconwindow");
            if (old.len > 0) if (app.find(old)) |o| if (o.isToplevel()) try app.wmOf(o).setProp(app.gpa, "iconfor", "");
            if (target) |icon| {
                const ist = app.wmOf(icon);
                try ist.setProp(app.gpa, "iconfor", w.path);
                ist.withdrawn = true;
                ist.iconic = false;
                icon.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
            }
        }
        try st.setProp(app.gpa, key, if (target) |x| x.path else "");
        return Value.empty;
    }
    if (eq(name, "colormapwindows")) {
        if (args.len == 0) return .{ .str = try a.dupe(u8, st.prop("colormapwindows")) };
        if (args.len > 1) return it.wrongArgs("wm colormapwindows window ?windowList?");
        const list = try it.list(args[0]);
        for (list) |v| {
            const p = try it.str(v);
            if (app.find(p) == null) return options.badWindow(it, p);
        }
        try st.setProp(app.gpa, "colormapwindows", try it.str(try ztcl.value.newList(a, list)));
        return Value.empty;
    }
    if (eq(name, "iconbitmap") or eq(name, "iconmask")) {
        if (args.len == 0) return .{ .str = try a.dupe(u8, st.prop(name)) };
        if (args.len > 1) return if (eq(name, "iconbitmap")) it.wrongArgs("wm iconbitmap window ?bitmap?") else it.wrongArgs("wm iconmask window ?bitmap?");
        const t = try it.str(args[0]);
        if (t.len > 0) try checkBitmap(it, app, t);
        try st.setProp(app.gpa, name, t);
        return Value.empty;
    }
    if (eq(name, "iconphoto")) {
        var words = args;
        const default = words.len > 0 and eq(try it.str(words[0]), "-default");
        if (default) words = words[1..];
        if (words.len == 0) return it.wrongArgs("wm iconphoto window ?-default? image1 ?image2 ...?");
        // The pixels of each photo go to the backend now, as Tk gives
        // them to the window manager at the call.
        const icons = try a.alloc(plat.TrayIcon, words.len);
        for (words, icons) |word, *icon| {
            const n = try it.str(word);
            const p = app.images.find(n) orelse return options.failCode(it, "TK WM ICONPHOTO PHOTO", null, "can't use \"{s}\" as iconphoto: not a photo image", .{n});
            icon.* = .{ .width = p.width, .height = p.height, .pixels = p.pixels };
        }
        if (app.winOf(w)) |win| app.platform.setIcon(win, icons, default);
        return Value.empty;
    }
    if (eq(name, "aspect") or eq(name, "grid") or eq(name, "iconposition")) {
        const is_grid = eq(name, "grid");
        // `wm grid` with no value set: the grid of a text or a listbox with
        // -setgrid 1, as Tk sets it for that widget.
        if (args.len == 0 and is_grid and st.prop("grid").len == 0) {
            const words = [_]Value{ .{ .str = "::ztk::priv::wmgrid" }, .{ .str = w.path } };
            return it.eval(try it.str(try ztcl.value.newList(a, &words)));
        }
        if (args.len == 0) return .{ .str = try a.dupe(u8, st.prop(name)) };
        const want: usize = if (eq(name, "iconposition")) 2 else 4;
        if (args.len != want) return if (eq(name, "aspect"))
            it.wrongArgs("wm aspect window ?minNumer minDenom maxNumer maxDenom?")
        else if (is_grid)
            it.wrongArgs("wm grid window ?baseWidth baseHeight widthInc heightInc?")
        else
            it.wrongArgs("wm iconposition window ?x y?");
        // An empty first value takes the value away, as in Tk.
        if ((try it.str(args[0])).len == 0) {
            try st.setProp(app.gpa, name, "");
            if (is_grid) w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            return Value.empty;
        }
        var vals: [4]i64 = undefined;
        for (args, 0..) |v, i| vals[i] = try options.intArg(it, v);
        if (eq(name, "aspect")) {
            for (vals) |v| if (v <= 0) return options.failCode(it, "TK VALUE ASPECT", null, "aspect number can't be <= 0", .{});
        } else if (is_grid) {
            const labels = [_][]const u8{ "baseWidth", "baseHeight", "widthInc", "heightInc" };
            for (vals, labels, 0..) |v, l, i| {
                if (i < 2 and v < 0) return options.failCode(it, "TK VALUE GRID", null, "{s} can't be < 0", .{l});
                if (i >= 2 and v <= 0) return options.failCode(it, "TK VALUE GRID", null, "{s} can't be <= 0", .{l});
            }
        }
        var out: std.ArrayListUnmanaged(Value) = .empty;
        for (vals[0..want]) |v| try out.append(a, .{ .int = v });
        try st.setProp(app.gpa, name, try it.str(try ztcl.value.newList(a, out.items)));
        if (is_grid) w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        return Value.empty;
    }
    if (eq(name, "command")) {
        if (args.len == 0) return .{ .str = try a.dupe(u8, st.prop("command")) };
        if (args.len > 1) return it.wrongArgs("wm command window ?value?");
        _ = try it.list(args[0]);
        try st.setProp(app.gpa, "command", try it.str(args[0]));
        return Value.empty;
    }
    // client and iconname store one text.
    if (args.len == 0) return .{ .str = try a.dupe(u8, st.prop(name)) };
    if (args.len > 1) return if (eq(name, "client")) it.wrongArgs("wm client window ?name?") else it.wrongArgs("wm iconname window ?newName?");
    try st.setProp(app.gpa, name, try it.str(args[0]));
    return Value.empty;
}

/// The requested size of a toplevel, as `winfo reqwidth` gives it and
/// as the window gets it with no `wm geometry`. As in Tk, the size is
/// the last request: the content asks while it sets the size of the
/// toplevel, and a change of -width or -height asks for that size. With
/// no request, as for an empty toplevel, the size is 200 by 200.
/// Tk refuses to iconify a window that the window manager does not
/// handle.
fn overrideIconify(it: *ztcl.Interp, path: []const u8) ztcl.Error!Value {
    return options.failCode(it, "TK WM ICONIFY OVERRIDE_REDIRECT", null, "can't iconify \"{s}\": override-redirect flag is set", .{path});
}

pub fn requested(app: *App, top: *Widget) geom.Size {
    const layout = @import("layout.zig");
    app.ensureStyle(top);
    layout.measureNow(top);
    const st = app.wmOf(top);
    const wd = options.get(top, "-width").value;
    const ht = options.get(top, "-height").value;
    const own: geom.Size = .{ .w = if (wd == .pixels) @max(wd.pixels, 0) else 0, .h = if (ht == .pixels) @max(ht.pixels, 0) else 0 };
    if (layout.propagates(top)) {
        st.requested = top.req;
    } else if (!std.meta.eql(own, st.own_req) and (own.w > 0 or own.h > 0)) {
        st.requested = .{ .w = @max(own.w, 1), .h = @max(own.h, 1) };
        st.req_new = true;
    }
    st.own_req = own;
    return st.requested;
}

/// The default of `wm maxsize`.
const default_maxsize: geom.Size = .{ .w = 10000, .h = 10000 };

fn clampInt(v: i64) i32 {
    return @intCast(std.math.clamp(v, std.math.minInt(i32), std.math.maxInt(i32)));
}

/// The toplevel whose icon window `w` is, or null.
fn iconFor(app: *App, w: *Widget) ztcl.Error!?*Widget {
    const owner = app.wmOf(w).prop("iconfor");
    if (owner.len == 0) return null;
    const o = app.find(owner) orelse return null;
    if (!o.isToplevel() or !eq(app.wmOf(o).prop("iconwindow"), w.path)) return null;
    return o;
}

/// A bitmap of `wm iconbitmap`: a built-in name or `@` and an XBM file.
fn checkBitmap(it: *ztcl.Interp, app: *App, name: []const u8) ztcl.Error!void {
    if (options.isBitmapName(name) or app.file_bitmaps.find(name) != null) return;
    if (name[0] != '@') return options.failCode(it, "TK LOOKUP BITMAP", name, "bitmap \"{s}\" not defined", .{name});
    const file = name[1..];
    const image = @import("image.zig");
    const text = image.bitmapText(it, "", file) catch
        return options.failCode(it, "TK BITMAP FILE_ERROR", null, "error reading bitmap file \"{s}\"", .{file});
    const x = image.parseXbm(it.alloc(), text) orelse
        return options.failCode(it, "TK BITMAP FILE_ERROR", null, "error reading bitmap file \"{s}\"", .{file});
    app.file_bitmaps.add(app.gpa, name, x.w, x.h, x.bits) catch return it.memError();
}

/// `wm protocol window ?name? ?command?`. As in Tk, a protocol that is
/// set again goes to the front of the list.
fn protocol(app: *App, st: *State, args: []const Value) ztcl.Error!Value {
    const it = app.it;
    const a = it.alloc();
    if (args.len > 2) return it.wrongArgs("wm protocol window ?name? ?command?");
    if (args.len == 0) {
        const out = try a.alloc(Value, st.protocols.items.len);
        for (st.protocols.items, out) |p, *slot| slot.* = .{ .str = try a.dupe(u8, p.name) };
        return ztcl.value.wrapList(a, out);
    }
    const proto = try it.str(args[0]);
    const at: ?usize = for (st.protocols.items, 0..) |p, i| {
        if (eq(p.name, proto)) break i;
    } else null;
    if (args.len == 1) return .{ .str = if (at) |i| try a.dupe(u8, st.protocols.items[i].script) else "" };
    const script = try it.str(args[1]);
    if (at) |i| {
        const old = st.protocols.orderedRemove(i);
        app.gpa.free(old.name);
        app.gpa.free(old.script);
    }
    if (eq(proto, "WM_DELETE_WINDOW")) {
        if (st.delete_script) |old| app.gpa.free(old);
        st.delete_script = if (script.len == 0) null else try app.gpa.dupe(u8, script);
    }
    if (script.len == 0) return Value.empty;
    const n = try app.gpa.dupe(u8, proto);
    errdefer app.gpa.free(n);
    const s = try app.gpa.dupe(u8, script);
    errdefer app.gpa.free(s);
    try st.protocols.insert(app.gpa, 0, .{ .name = n, .script = s });
    return Value.empty;
}

/// True when the toplevel is on the screen.
fn onScreen(app: *App, w: *Widget) bool {
    const st = app.wmOf(w);
    return w.mapped and !st.withdrawn and !st.iconic;
}

/// `wm stackorder window ?isabove|isbelow window?`. ztk keeps "." at the
/// bottom and the other toplevels in the order of their creation.
fn stackorder(app: *App, w: *Widget, args: []const Value) ztcl.Error!Value {
    const it = app.it;
    const a = it.alloc();
    var order: std.ArrayListUnmanaged(*Widget) = .empty;
    if (app.root) |r| try order.append(a, r);
    try order.appendSlice(a, app.tops.items);
    if (args.len == 0) {
        var out: std.ArrayListUnmanaged(Value) = .empty;
        for (order.items) |t| {
            const inside = t == w or (std.mem.startsWith(u8, t.path, w.path) and (eq(w.path, ".") or (t.path.len > w.path.len and t.path[w.path.len] == '.')));
            if (inside and onScreen(app, t)) try out.append(a, .{ .str = try a.dupe(u8, t.path) });
        }
        return ztcl.value.wrapList(a, out.items);
    }
    if (args.len != 2) return it.wrongArgs("wm stackorder window ?isabove|isbelow window?");
    const p2 = try it.str(args[1]);
    const w2 = app.find(p2) orelse return options.badWindow(it, p2);
    if (!w2.isToplevel()) return options.failCode(it, "TK WM STACK TOPLEVEL", null, "window \"{s}\" isn't a top-level window", .{p2});
    for ([_]*Widget{ w, w2 }) |x| if (!onScreen(app, x))
        return options.failCode(it, "TK WM STACK MAPPED", null, "window \"{s}\" isn't mapped", .{x.path});
    const above = try options.lookup(it, "argument", &.{ "isabove", "isbelow" }, try it.str(args[0]), .prefix) == 0;
    const at1 = std.mem.indexOfScalar(*Widget, order.items, w).?;
    const at2 = std.mem.indexOfScalar(*Widget, order.items, w2).?;
    return .{ .int = @intFromBool(if (above) at1 > at2 else at1 < at2) };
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
    });
}

/// `wm attributes window ?-attribute ?value ...??`: -alpha, -topmost,
/// -zoomed, -fullscreen, and -type, in the order of `wish` 8.6 on X11,
/// and -orientation and -zoom of ztk. The values are checked and stored
/// one by one, as in Tk, so an error keeps the values before it.
fn attributes(app: *App, w: *Widget, st: *State, args: []const Value) ztcl.Error!Value {
    const it = app.it;
    const a = it.alloc();
    const keys = [_][]const u8{ "-alpha", "-topmost", "-zoomed", "-fullscreen", "-type", "-orientation", "-zoom" };
    const defaults = [_][]const u8{ "1.0", "0", "0", "0", "", "any", "1.0" };
    // The user can maximize a window with its title bar, so a backend
    // with the zoomed state gives the value of the window now.
    if (app.winOf(w)) |win| if (app.platform.windowZoomed(win)) |z| {
        st.setProp(app.gpa, "-zoomed", if (z) "1" else "0") catch return it.memError();
    };
    if (args.len == 0) {
        var out = try a.alloc(Value, keys.len * 2);
        for (keys, defaults, 0..) |k, d, i| {
            const v = st.prop(k);
            out[2 * i] = .{ .str = k };
            out[2 * i + 1] = .{ .str = try a.dupe(u8, if (v.len > 0 or eq(k, "-type")) v else d) };
        }
        return ztcl.value.wrapList(a, out);
    }
    if (args.len == 1) {
        const i = try options.lookup(it, "attribute", &keys, try it.str(args[0]), .prefix);
        const v = st.prop(keys[i]);
        return .{ .str = try a.dupe(u8, if (v.len > 0 or i == 4) v else defaults[i]) };
    }
    if (args.len % 2 != 0) return it.wrongArgs("wm attributes window ?-attribute ?value ...??");
    var k: usize = 0;
    var state_changed = false;
    defer if (state_changed) applyState(app, w, st);
    while (k < args.len) : (k += 2) {
        const i = try options.lookup(it, "attribute", &keys, try it.str(args[k]), .prefix);
        const v = args[k + 1];
        var text = try it.str(v);
        switch (i) {
            // -alpha is a double from 0 to 1.
            0 => {
                const n = (Value{ .str = text }).asNumber() orelse
                    return options.failCode(it, "TCL VALUE NUMBER", null, "expected floating-point number but got \"{s}\"", .{text});
                var d: f64 = if (n == .int) @floatFromInt(n.int) else n.double;
                if (std.math.isNan(d)) return options.failCode(it, "TCL VALUE DOUBLE NAN", null, "floating point value is Not a Number", .{});
                d = std.math.clamp(d, 0, 1);
                text = try it.str(.{ .double = d });
            },
            // -topmost, -zoomed, and -fullscreen are booleans of Tcl.
            1, 2, 3 => {
                text = if (try options.boolArg(it, v)) "1" else "0";
                state_changed = true;
            },
            // -orientation (a ztk addition): the orientation of the
            // screen that a phone keeps for the window.
            5 => {
                const o = std.meta.stringToEnum(plat.Orientation, text) orelse return it.fail("bad orientation \"{s}\": must be any, landscape, or portrait", .{text});
                if (app.winOf(w)) |win| app.platform.setOrientation(win, o);
            },
            // -zoom (a ztk addition): a factor of the density of the
            // window, from 0.25 to 8, that makes the content larger.
            6 => {
                const f = std.fmt.parseFloat(f32, text) catch return it.fail("expected floating-point number but got \"{s}\"", .{text});
                if (!(f >= 0.25 and f <= 8)) return it.fail("bad zoom \"{s}\": must be from 0.25 to 8", .{text});
                if (app.winOf(w)) |win| app.platform.setZoom(win, f);
            },
            else => {},
        }
        st.setProp(app.gpa, keys[i], text) catch return it.memError();
    }
    return Value.empty;
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

const tk_names = "appdata, appname, busy, caret, fontchooser, inactive, insets, scaling, touchscreen, useinputmethods, or windowingsystem";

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
    return it.fail("bad option \"{s}\": must be form or os", .{sub});
}

/// `tk scaling ?number?` and `tk windowingsystem`.
pub fn cmdTk(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs("tk subcommand ?arg ...?");
    const sub = try it.str(argv[1]);
    if (eq(sub, "windowingsystem")) {
        if (argv.len != 2) return it.wrongArgs("tk windowingsystem");
        return .{ .str = windowingSystem() };
    }
    if (eq(sub, "scaling")) {
        if (argv.len == 2) return .{ .double = app.scaling };
        if (argv.len != 3) return it.wrongArgs("tk scaling ?-displayof window? ?factor?");
        const text = try it.str(argv[2]);
        const v = std.fmt.parseFloat(f64, text) catch return it.fail("expected floating-point number but got \"{s}\"", .{text});
        if (!(v > 0) or v > 100) return it.fail("expected floating-point number but got \"{s}\"", .{text});
        app.scaling = v;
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
        const dir = if (app.platform.app_data.len > 0) app.platform.app_data else app.desktop_data;
        if (dir.len == 0) return Value.empty;
        return .{ .str = try @import("scriptpaths.zig").toScript(it, dir) };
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
        const w = app.find(path) orelse return it.fail("bad window path name \"{s}\"", .{path});
        if (!w.isToplevel()) return it.fail("window \"{s}\" isn't a top-level window", .{path});
        const st = app.wmOf(w);
        const text = try std.fmt.allocPrint(it.alloc(), "top {d} left {d} bottom {d} right {d} keyboard {d}", .{ st.insets.top, st.insets.left, st.insets.bottom, st.insets.right, st.keyboard });
        return .{ .str = text };
    }
    return it.fail("unknown or ambiguous subcommand \"{s}\": must be " ++ tk_names, .{sub});
}

test "wm: geometry parse" {
    try std.testing.expectEqual(@as(i32, 300), parseGeometry("300x200").?.size.?.w);
    try std.testing.expectEqual(@as(i32, 200), parseGeometry("300x200+10+20").?.size.?.h);
    try std.testing.expect(parseGeometry("bogus") == null);
    try std.testing.expect(parseGeometry("300x200+1") == null);
}
