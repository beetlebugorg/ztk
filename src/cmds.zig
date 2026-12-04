//! The registration of all commands of ztk, and the commands `destroy`
//! and `winfo`. Only this file and the widget constructors call `register`.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const app_mod = @import("app.zig");
const widget = @import("widget.zig");
const frame = @import("widgets/frame.zig");
const loop = @import("loop.zig");
const style = @import("style.zig");
const toplevel = @import("widgets/toplevel.zig");
const grid = @import("grid.zig");
const label = @import("widgets/label.zig");
const button = @import("widgets/button.zig");
const entry = @import("widgets/entry.zig");
const wm = @import("wm.zig");
const bind = @import("bind.zig");
const dispatch = @import("dispatch.zig");
const focus = @import("focus.zig");
const geom = @import("base/geom.zig");
const options = @import("options.zig");
const features = @import("features.zig");
const App = app_mod.App;
const Value = ztcl.Value;

pub fn register(app: *App) !void {
    const it = app.it;
    features.install();
    _ = try it.eval("namespace eval ::ztk::priv {}");
    it.user = app;
    try @import("filedialog.zig").register(app);
    try it.register("frame", widget.classCommand(&frame.class));
    // Tk also has the classic widget as `tk::frame`.
    try it.register("tk::frame", widget.classCommand(&frame.class));
    try app.classes.put(app.gpa, "frame", &frame.class);
    try loop.register(app);
    try it.register("ztk::style", style.cmdStyle);
    try it.register("ztk::class", style.cmdClass);
    try it.register("ztk::animate", @import("animate.zig").cmdAnimate);
    try it.register("grab", @import("grab.zig").cmdGrab);
    try it.register("ztk::wasm::run", @import("wasmapp.zig").cmdRun);
    try it.register("ztk::wasm::utf8", @import("wasmapp.zig").cmdUtf8);
    try it.register("bgerror", App.cmdBgerror);
    try it.register("ztk::tooltip", @import("grab.zig").cmdTooltip);
    try it.register("ztk::clock", @import("animate.zig").cmdClock);
    try it.register("ztk::game", @import("game/game.zig").cmdGame);
    try it.register("ztk::priv::gameview", @import("game/game.zig").cmdView);
    try it.register("ztk::tray", @import("tray.zig").cmdTray);
    try it.register("ztk::taskbar", @import("taskbar.zig").cmdTaskbar);
    try it.register("ztk::recent", @import("recent.zig").cmdRecent);
    try it.register("ztk::hotkey", @import("hotkey.zig").cmdHotkey);
    try it.register("tkdnd::drop_target", @import("dnd.zig").cmdDropTarget);
    try it.register("ztk::dnd", @import("dnd.zig").cmdDnd);
    try it.register("ztk::has", @import("tray.zig").cmdHas);
    try it.register("ztk::platform", @import("wm.zig").cmdPlatform);
    try it.register("ztk::mac::dockmenu", @import("macapi.zig").cmdDockMenu);
    try it.register("ztk::mac::tabbing", @import("macapi.zig").cmdTabbing);
    try it.register("ztk::win::backdrop", @import("winapi.zig").cmdBackdrop);
    try it.register("ztk::win::fileassoc", @import("winapi.zig").cmdFileAssoc);
    try it.register("ztk::win::jumplist", @import("winapi.zig").cmdJumpList);
    try it.register("ztk::win::thumbbar", @import("winapi.zig").cmdThumbBar);
    try it.register("ztk::limit", cmdLimit);
    try @import("snapshot.zig").register(it);
    try @import("inject.zig").register(it);
    try @import("debug.zig").register(it);
    try it.register("interp", cmdInterp);
    try it.register("destroy", cmdDestroy);
    try it.register("exit", cmdExit);
    try it.register("winfo", cmdWinfo);
    try it.register("raise", cmdRaise);
    try it.register("lower", cmdLower);
    try it.register("grid", grid.command);
    try it.register("pack", @import("pack.zig").command);
    try it.register("flex", @import("flex.zig").command);
    // `ztk::flex` is a second name of the same command.
    try it.register("ztk::flex", @import("flex.zig").command);
    try it.register("place", @import("place.zig").command);
    try it.register("label", widget.classCommand(&label.class));
    // Tk also has the classic widget as `tk::label`.
    try it.register("tk::label", widget.classCommand(&label.class));
    try app.classes.put(app.gpa, "label", &label.class);
    try it.register("ztk::priv::textvar", label.cmdTextvar);
    try it.register("wm", wm.cmdWm);
    try it.register("bind", bind.cmdBind);
    try it.register("bindtags", bind.cmdBindtags);
    try it.register("event", dispatch.cmdEvent);
    try focus.register(app);
    try @import("complete.zig").register(app);
    try button.register(app);
    try @import("widgets/check.zig").register(app);
    try @import("widgets/labelframe.zig").register(app);
    try @import("widgets/message.zig").register(app);
    try @import("widgets/scale.zig").register(app);
    try @import("widgets/scrollbar.zig").register(app);
    try @import("widgets/listbox.zig").register(app);
    if (comptime features.on("text")) try @import("widgets/text.zig").register(app);
    try @import("widgets/paned.zig").register(app);
    if (comptime features.on("terminal")) try @import("term/widget.zig").register(app);
    try @import("widgets/menu.zig").register(app);
    try @import("widgets/menubutton.zig").register(app);
    try entry.register(app);
    try @import("widgets/spinbox.zig").register(app);
    try @import("ttk/widgets.zig").register(app);
    try @import("ttk/range.zig").register(app);
    try @import("ttk/combobox.zig").register(app);
    if (comptime features.on("notebook")) try @import("ttk/notebook.zig").register(app);
    if (comptime features.on("treeview")) try @import("ttk/treeview.zig").register(app);
    try it.register("font", @import("fontcmd.zig").cmdFont);
    try it.register("option", @import("optiondb.zig").cmdOption);
    try @import("fontcmd.zig").init(app);
    try it.register("clipboard", @import("clipboard.zig").command);
    if (comptime features.on("canvas")) {
        try @import("canvas/canvas.zig").register(app);
    } else try it.register("image", @import("image.zig").cmdImage);
    try it.register("ztk::photo", @import("photo_ops.zig").command);
    try it.register("tk", wm.cmdTk);
    app.root = try widget.makeNode(app, &toplevel.root_class, ".", null);
    try toplevel.register(app);
    // The title of a window with no `wm title` is the name of the app, as
    // in wish.
    const win = try app.platform.createWindow(.{ .dark = app.env.dark, .title = app.app_name });
    win.user = app.root;
    app.window = win;
    app.root.?.data = win;
    app.root.?.mapped = true;
    app.root.?.geom = .{ .w = win.size.w, .h = win.size.h };
    try @import("dialogs.zig").register(app);
    try @import("native/command.zig").register(app);
    _ = try it.eval(@embedFile("library/tk.tcl"));
}

/// `ztk::limit ?-compute units? ?-memory bytes? script`: runs the script in
/// the frame of the caller with a lower compute limit and memory limit. A
/// child interpreter gets the limits of its caller, so
/// `ztk::limit -compute 1000 {interp eval c $text}` bounds the child. The
/// compute units that the script used count against the limit of the caller, and
/// the old memory limit comes back at the end. A script inside cannot
/// catch the end of its limit, and the caller of `ztk::limit` can.
fn cmdLimit(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const usage = "ztk::limit ?-compute units? ?-memory bytes? script";
    if (argv.len < 2 or argv.len % 2 != 0) return it.wrongArgs(usage);
    var units: u64 = it.compute_limit;
    var memory: usize = it.mem_limit;
    var i: usize = 1;
    while (i + 1 < argv.len) : (i += 2) {
        const o = try it.str(argv[i]);
        const n = try it.int(argv[i + 1]);
        if (n < 0) return it.fail("expected a count of 0 or more but got \"{d}\"", .{n});
        if (std.mem.eql(u8, o, "-compute")) {
            units = @min(units, @as(u64, @intCast(n)));
        } else if (std.mem.eql(u8, o, "-memory")) {
            memory = @min(memory, it.memUsed() +| @as(usize, @intCast(n)));
        } else return it.fail("bad option \"{s}\": must be -compute or -memory", .{o});
    }
    const script = try it.compile(try it.alloc().dupe(u8, try it.str(argv[argv.len - 1])));
    const old_units = it.compute_limit;
    const old_memory = it.mem_limit;
    it.compute_limit = units;
    it.mem_limit = memory;
    const r = it.evalScript(script);
    it.compute_limit = old_units -| (units - it.compute_limit);
    it.mem_limit = old_memory;
    // A request that the lower memory limit refused sets a flag on the
    // counter of the root, and `catch` passes each error on while the
    // flag is set. The error ends here, as at the top level of an eval.
    var root = it;
    while (root.parent) |p| root = p;
    if (root.counter.refused) {
        root.counter.clearRefused();
        return it.memError();
    }
    return r;
}

/// The first call of `interp` turns on the capability of ztcl, which
/// puts the real command in place, and runs the call again. A child
/// interpreter has at most the capabilities of its parent, so `interp`
/// gives a script no host access. The capability is off until a script
/// uses it, because a compact of the memory needs no capability.
fn cmdInterp(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    // With `--allow interp`, the capability is on before this command
    // replaced the real one: the bit goes off, so `allow` puts the real
    // command back.
    const bit = @backingInt(ztcl.interp.Capability.interp);
    it.capabilities &= ~@as(@TypeOf(it.capabilities), bit);
    try it.allow(bit);
    return it.callWords(argv);
}

/// `exit ?code?`: ends the program through the hook that the program gave.
fn cmdExit(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len > 2) return it.wrongArgs("exit ?returnCode?");
    const code: i64 = if (argv.len == 2) try it.int(argv[1]) else 0;
    const f = app.on_exit orelse return it.fail("exit is not available here", .{});
    f(@intCast(std.math.clamp(code, 0, 255)));
}

fn cmdDestroy(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    for (argv[1..]) |a| {
        if (app.find(try it.str(a))) |w| widget.destroy(w);
    }
    return Value.empty;
}

/// The atoms that the X protocol defines, with the numbers 1 to 68.
const x_atoms = [_][]const u8{
    "PRIMARY",       "SECONDARY",     "ARC",                "ATOM",                "BITMAP",           "CARDINAL",          "COLORMAP",         "CURSOR",
    "CUT_BUFFER0",   "CUT_BUFFER1",   "CUT_BUFFER2",        "CUT_BUFFER3",         "CUT_BUFFER4",      "CUT_BUFFER5",       "CUT_BUFFER6",      "CUT_BUFFER7",
    "DRAWABLE",      "FONT",          "INTEGER",            "PIXMAP",              "POINT",            "RECTANGLE",         "RESOURCE_MANAGER", "RGB_COLOR_MAP",
    "RGB_BEST_MAP",  "RGB_BLUE_MAP",  "RGB_DEFAULT_MAP",    "RGB_GRAY_MAP",        "RGB_GREEN_MAP",    "RGB_RED_MAP",       "STRING",           "VISUALID",
    "WINDOW",        "WM_COMMAND",    "WM_HINTS",           "WM_CLIENT_MACHINE",   "WM_ICON_NAME",     "WM_ICON_SIZE",      "WM_NAME",          "WM_NORMAL_HINTS",
    "WM_SIZE_HINTS", "WM_ZOOM_HINTS", "MIN_SPACE",          "NORM_SPACE",          "MAX_SPACE",        "END_SPACE",         "SUPERSCRIPT_X",    "SUPERSCRIPT_Y",
    "SUBSCRIPT_X",   "SUBSCRIPT_Y",   "UNDERLINE_POSITION", "UNDERLINE_THICKNESS", "STRIKEOUT_ASCENT", "STRIKEOUT_DESCENT", "ITALIC_ANGLE",     "X_HEIGHT",
    "QUAD_WIDTH",    "WEIGHT",        "POINT_SIZE",         "RESOLUTION",          "COPYRIGHT",        "NOTICE",            "FONT_NAME",        "FAMILY_NAME",
    "FULL_NAME",     "CAP_HEIGHT",    "WM_CLASS",           "WM_TRANSIENT_FOR",
};

/// The number of an atom name: a predefined atom of X, or the next
/// number after them at the first use of a name, as an X server does.
fn atomOf(app: *App, name: []const u8) !i64 {
    for (x_atoms, 1..) |n, i| if (std.mem.eql(u8, n, name)) return @intCast(i);
    if (app.atoms.getIndex(name)) |i| return @intCast(x_atoms.len + 1 + i);
    const own = try app.gpa.dupe(u8, name);
    errdefer app.gpa.free(own);
    try app.atoms.put(app.gpa, own, {});
    return @intCast(x_atoms.len + app.atoms.count());
}

/// The name of an atom number, or null.
fn atomName(app: *App, id: i64) ?[]const u8 {
    if (id >= 1 and id <= x_atoms.len) return x_atoms[@intCast(id - 1)];
    const k = std.math.cast(usize, id - @as(i64, x_atoms.len) - 1) orelse return null;
    if (k < app.atoms.count()) return app.atoms.keys()[k];
    return null;
}

const winfo_options = "cells, children, class, colormapfull, depth, geometry, height, id, ismapped, manager, name, parent, pointerx, pointery, pointerxy, reqheight, reqwidth, rootx, rooty, screen, screencells, screendepth, screenheight, screenwidth, screenmmheight, screenmmwidth, screenvisual, server, toplevel, viewable, visual, visualid, vrootheight, vrootwidth, vrootx, vrooty, width, x, y, atom, atomname, containing, interps, pathname, exists, fpixels, pixels, rgb, or visualsavailable";

/// The subcommands of winfo in the order of the list of wish, for a
/// lookup by a unique prefix.
const winfo_names = blk: {
    @setEvalBranchQuota(20000);
    var out: [std.enums.values(Winfo).len][]const u8 = undefined;
    var it = std.mem.tokenizeAny(u8, winfo_options, ", ");
    var n: usize = 0;
    while (it.next()) |word| {
        if (std.mem.eql(u8, word, "or")) continue;
        out[n] = word;
        n += 1;
    }
    break :blk out;
};

const Winfo = enum { children, exists, parent, class, name, toplevel, manager, x, y, width, height, reqwidth, reqheight, rootx, rooty, ismapped, viewable, geometry, rgb, cells, colormapfull, depth, id, pointerx, pointery, pointerxy, screen, screencells, screendepth, screenheight, screenwidth, screenmmheight, screenmmwidth, screenvisual, server, visual, visualid, vrootheight, vrootwidth, vrootx, vrooty, atom, atomname, containing, interps, pathname, fpixels, pixels, visualsavailable };

/// The words after `-displayof window`, for the subcommands of winfo
/// that take that option. `n` is the count of the other words. As in
/// Tk, the option may be short, and the window must exist.
fn afterDisplayof(it: *ztcl.Interp, app: *App, words: []const Value, n: usize) ztcl.Error![]const Value {
    if (words.len != n + 2) return words;
    const opt = try it.str(words[0]);
    if (opt.len < 2 or !std.mem.startsWith(u8, "-displayof", opt)) return words;
    const p = try it.str(words[1]);
    if (app.lookup(p) == null) return options.badWindow(it, p);
    return words[2..];
}

/// The requested size of a widget as `winfo reqwidth` gives it.
fn reqSize(app: *App, w: *widget.Widget) geom.Size {
    if (w.isToplevel()) return @import("wm.zig").requested(app, w);
    app.ensureStyle(w);
    @import("layout.zig").measureNow(w);
    return w.req;
}

fn cmdWinfo(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return it.wrongArgs("winfo option ?arg?");
    const which = std.meta.stringToEnum(Winfo, winfo_names[try options.lookup(it, "option", &winfo_names, try it.str(argv[1]), .prefix)]).?;
    const sub = @tagName(which);
    if (which == .rgb) {
        // `winfo rgb window color`: the color as three 16-bit values.
        if (argv.len != 4) return it.wrongArgs("winfo rgb window colorName");
        const p = try it.str(argv[2]);
        if (app.lookup(p) == null) return options.badWindow(it, p);
        const name = try it.str(argv[3]);
        const c = geom.Color.parseTk(name) orelse {
            if (name.len > 0 and name[0] == '#') return options.failCode(it, "TK VALUE COLOR", null, "invalid color name \"{s}\"", .{name});
            return options.failCode(it, "TK LOOKUP COLOR", name, "unknown color name \"{s}\"", .{name});
        };
        const vals = [_]Value{ .{ .int = @as(i64, c.r) * 257 }, .{ .int = @as(i64, c.g) * 257 }, .{ .int = @as(i64, c.b) * 257 } };
        return try ztcl.value.newList(it.alloc(), &vals);
    }
    const a0 = it.alloc();
    switch (which) {
        .fpixels, .pixels => {
            if (argv.len != 4) return if (which == .pixels) it.wrongArgs("winfo pixels window number") else it.wrongArgs("winfo fpixels window number");
            const p = try it.str(argv[2]);
            if (app.lookup(p) == null) return options.badWindow(it, p);
            const t = std.mem.trim(u8, try it.str(argv[3]), " ");
            // The codes of wish 8.6.16.
            if (which == .pixels) return .{ .int = try screenPixels(it, app, t) };
            const d = options.parseDistance(t, app.scaling) orelse
                return options.failCode(it, "TK VALUE SCREEN_DISTANCE", null, "bad screen distance \"{s}\"", .{t});
            return .{ .double = d };
        },
        .containing => {
            const rest = try afterDisplayof(it, app, argv[2..], 2);
            if (rest.len != 2) return it.wrongArgs("winfo containing ?-displayof window? rootX rootY");
            const x = try screenPixels(it, app, try it.str(rest[0]));
            const y = try screenPixels(it, app, try it.str(rest[1]));
            const w = containing(app, x, y) orelse return Value.empty;
            return .{ .str = try a0.dupe(u8, w.path) };
        },
        .interps => {
            const rest = try afterDisplayof(it, app, argv[2..], 0);
            if (rest.len != 0) return it.wrongArgs("winfo interps ?-displayof window?");
            return try ztcl.value.newList(a0, &.{.{ .str = try a0.dupe(u8, app.app_name) }});
        },
        .atom => {
            const rest = try afterDisplayof(it, app, argv[2..], 1);
            if (rest.len != 1) return it.wrongArgs("winfo atom ?-displayof window? name");
            return .{ .int = try atomOf(app, try it.str(rest[0])) };
        },
        .atomname, .pathname => {
            const rest = try afterDisplayof(it, app, argv[2..], 1);
            if (rest.len != 1) return if (which == .pathname) it.wrongArgs("winfo pathname ?-displayof window? id") else it.wrongArgs("winfo atomname ?-displayof window? id");
            const id = try it.str(rest[0]);
            const n = try it.int(rest[0]);
            if (which == .pathname) {
                const w = if (std.math.cast(u32, n)) |k| app.ofId(k) else null;
                if (w) |x| return .{ .str = try a0.dupe(u8, x.path) };
                return options.failCode(it, "TK LOOKUP WINDOW", id, "window id \"{s}\" doesn't exist in this application", .{id});
            }
            if (atomName(app, n)) |name| return .{ .str = try a0.dupe(u8, name) };
            return options.failCode(it, "TK LOOKUP ATOM", id, "no atom exists with id \"{s}\"", .{id});
        },
        .visualsavailable => {
            if (argv.len != 3 and argv.len != 4) return it.wrongArgs("winfo visualsavailable window ?includeids?");
            const p = try it.str(argv[2]);
            if (app.lookup(p) == null) return options.badWindow(it, p);
            return try ztcl.value.newList(a0, &.{.{ .str = "truecolor 24" }});
        },
        else => {},
    }
    if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"winfo {s} window\"", .{sub});
    const path = try it.str(argv[2]);
    if (which == .exists) return .{ .int = @intFromBool(app.find(path) != null) };
    // `wish` answers for a widget that is being deleted, and `exists` gives 0.
    const w = app.lookup(path) orelse return options.badWindow(it, path);
    const a = it.alloc();
    switch (which) {
        .exists, .rgb, .fpixels, .pixels, .containing, .interps, .atom, .atomname, .pathname, .visualsavailable => unreachable,
        .cells, .screencells => return .{ .int = 256 },
        .colormapfull => return .{ .int = 0 },
        .depth, .screendepth => return .{ .int = 24 },
        .id => return .{ .str = try std.fmt.allocPrint(a, "0x{x:0>8}", .{w.windowId()}) },
        .pointerx, .pointery, .pointerxy => {
            const p = app.dispatch.pointer;
            if (which == .pointerx) return .{ .int = p.x };
            if (which == .pointery) return .{ .int = p.y };
            return try ztcl.value.newList(a, &.{ .{ .int = p.x }, .{ .int = p.y } });
        },
        .screen => return .{ .str = ":0.0" },
        .server => return .{ .str = "ztk" },
        .visual, .screenvisual => return .{ .str = "truecolor" },
        .visualid => return .{ .str = "0x21" },
        .screenwidth, .vrootwidth => return .{ .int = app.screenSize().w },
        .screenheight, .vrootheight => return .{ .int = app.screenSize().h },
        .vrootx, .vrooty => return .{ .int = 0 },
        .screenmmwidth, .screenmmheight => {
            const px: f64 = @floatFromInt(if (which == .screenmmwidth) app.screenSize().w else app.screenSize().h);
            return .{ .int = @intFromFloat(@round(px / app.scaling / 72.0 * 25.4)) };
        },
        .children => {
            const items = try a.alloc(Value, w.children.items.len);
            for (w.children.items, items) |c, *slot| slot.* = .{ .str = try a.dupe(u8, c.path) };
            return ztcl.value.wrapList(a, items);
        },
        .parent => return if (w.parent) |p| .{ .str = try a.dupe(u8, p.path) } else Value.empty,
        .class => return .{ .str = try a.dupe(u8, w.tk_class) },
        .name => return .{ .str = try a.dupe(u8, if (w.parent == null) app.app_name else w.name()) },
        // A child whose parent was deleted first has no toplevel, as in `wish`.
        .toplevel => return if (w.parent == null and !w.isToplevel()) Value.empty else .{ .str = try a.dupe(u8, w.toplevel().path) },
        .x => return .{ .int = w.geom.x },
        .y => return .{ .int = w.geom.y },
        .width => return .{ .int = w.geom.w },
        .height => return .{ .int = w.geom.h },
        .reqwidth, .reqheight => {
            const r = reqSize(app, w);
            return .{ .int = if (which == .reqwidth) r.w else r.h };
        },
        .rootx, .rooty => {
            var v: i32 = 0;
            var x: ?*widget.Widget = w;
            while (x) |p| : (x = p.parent) v +|= if (which == .rootx) p.geom.x else p.geom.y;
            return .{ .int = v };
        },
        // A withdrawn or iconic toplevel is not mapped, as in Tk.
        .ismapped => return .{ .int = @intFromBool(w.mapped and !(w.isToplevel() and (app.wmOf(w).withdrawn or app.wmOf(w).iconic))) },
        .viewable => {
            var x: ?*widget.Widget = w;
            while (x) |p| : (x = p.parent) {
                if (!p.mapped) return .{ .int = 0 };
                if (p.isToplevel()) return .{ .int = @intFromBool(!app.wmOf(p).withdrawn and !app.wmOf(p).iconic) };
            }
            return .{ .int = @intFromBool(!app.wm.withdrawn) };
        },
        .geometry => return .{ .str = try std.fmt.allocPrint(a, "{d}x{d}+{d}+{d}", .{ w.geom.w, w.geom.h, w.geom.x, w.geom.y }) },
        .manager => return .{ .str = if (w.manager) |m| m.name else if (w.parent == null) "wm" else "" },
    }
}

/// A screen distance of `winfo pixels` and `winfo containing`, with the
/// error code of wish 8.6.16.
fn screenPixels(it: *ztcl.Interp, app: *App, text: []const u8) ztcl.Error!i32 {
    return options.parsePixels(text, app.scaling) orelse
        options.failCode(it, "TK VALUE FRACTIONAL_PIXELS", null, "bad screen distance \"{s}\"", .{text});
}

/// The widget at a point of the screen: the deepest mapped widget of
/// the mapped toplevel that holds the point. A toplevel made later is
/// above an earlier one.
fn containing(app: *App, x: i32, y: i32) ?*widget.Widget {
    var best: ?*widget.Widget = null;
    const root: []const *widget.Widget = if (app.root) |r| &.{r} else &.{};
    for ([_][]const *widget.Widget{ root, app.tops.items }) |list| for (list) |top| {
        if (!top.mapped or app.wmOf(top).withdrawn or app.wmOf(top).iconic) continue;
        const rx = rootPos(top, true);
        const ry = rootPos(top, false);
        if (x < rx or y < ry or x >= rx + top.geom.w or y >= ry + top.geom.h) continue;
        best = dispatch.widgetAt(top, x - rx, y - ry);
    };
    return best;
}

fn rootPos(w: *widget.Widget, horizontal: bool) i32 {
    var v: i32 = 0;
    var x: ?*widget.Widget = w;
    while (x) |p| : (x = p.parent) v +|= if (horizontal) p.geom.x else p.geom.y;
    return v;
}

// ---- raise and lower ----

fn cmdRaise(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return restack(it, argv, true);
}

fn cmdLower(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return restack(it, argv, false);
}

/// `raise window ?aboveThis?` and `lower window ?belowThis?`: move the
/// widget in the stacking order of its siblings, which is the order of
/// the children of the parent. The paint draws the children in that
/// order, so the last one is on top. A reference widget stands for its
/// ancestor that is a sibling of the widget. A toplevel keeps its place.
fn restack(it: *ztcl.Interp, argv: []const Value, up: bool) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    const word = if (up) "raise" else "lower";
    if (argv.len != 2 and argv.len != 3) return it.fail("wrong # args: should be \"{s} window ?{s}?\"", .{ word, if (up) "aboveThis" else "belowThis" });
    const p = try it.str(argv[1]);
    const w = app.find(p) orelse return it.fail("bad window path name \"{s}\"", .{p});
    var ref: ?*widget.Widget = null;
    if (argv.len == 3) {
        const rp = try it.str(argv[2]);
        ref = app.find(rp) orelse return it.fail("bad window path name \"{s}\"", .{rp});
    }
    if (w.isToplevel()) return Value.empty;
    const parent = w.parent orelse return Value.empty;
    var sib: ?*widget.Widget = null;
    if (ref) |r| {
        var x: ?*widget.Widget = r;
        while (x) |y| : (x = y.parent) {
            if (y.parent == parent) {
                sib = y;
                break;
            }
        }
        if (sib == null) return it.fail("can't {s} \"{s}\" {s} \"{s}\"", .{ word, p, if (up) "above" else "below", try it.str(argv[2]) });
        if (sib.? == w) return Value.empty;
    }
    const list = &parent.children;
    const from = std.mem.indexOfScalar(*widget.Widget, list.items, w) orelse return Value.empty;
    _ = list.orderedRemove(from);
    const to: usize = if (sib) |sw| blk: {
        const k = std.mem.indexOfScalar(*widget.Widget, list.items, sw).?;
        break :blk if (up) k + 1 else k;
    } else if (up) list.items.len else 0;
    list.insert(app.gpa, to, w) catch return error.OutOfMemory;
    parent.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    return Value.empty;
}
