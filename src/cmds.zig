//! The registration of all commands of ztk, and the commands `destroy`
//! and `winfo`. Only this file and the widget constructors call `register`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const menu_w = @import("widgets/menu.zig");
const menudraw = @import("widgets/menudraw.zig");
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
    try it.register("ztk::accessible", @import("a11y.zig").cmdAccessible);
    try it.register("ztk::announce", @import("a11y.zig").cmdAnnounce);
    try it.register("ztk::animate", @import("animate.zig").cmdAnimate);
    try it.register("grab", @import("grab.zig").cmdGrab);
    try it.register("ztk::wasm::run", @import("wasmapp.zig").cmdRun);
    try it.register("ztk::wasm::worker", @import("wasmapp.zig").cmdWorker);
    try it.register("ztk::wasm::utf8", @import("wasmapp.zig").cmdUtf8);
    try it.register("bgerror", App.cmdBgerror);
    try it.register("ztk::priv::scroll_retry", @import("scroll.zig").cmdRetry);
    try @import("wm.zig").watchWindowing(@import("app.zig").App.of(it));
    try it.register("ztk::tooltip", @import("grab.zig").cmdTooltip);
    // The cluster commands of Tk 9 with the segmentation of ztcl, as Tk
    // with ICU has them (cluster.test of Tk 9.1).
    if (it.tcl9()) {
        try it.register("::tk::startOfCluster", @import("cluster.zig").cmdStart);
        try it.register("::tk::endOfCluster", @import("cluster.zig").cmdEnd);
        const words = @import("widgets/textwords.zig");
        try it.register("::tk::startOfPreviousWord", words.cmdStartOfPrevious);
        try it.register("::tk::endOfWord", words.cmdEnd);
        try it.register("::tk::startOfNextWord", words.cmdStartOfNext);
    }
    try it.register("ztk::clock", @import("animate.zig").cmdClock);
    try it.register("ztk::game", @import("game/game.zig").cmdGame);
    try it.register("ztk::scene", @import("scenecmd.zig").cmdScene);
    if (comptime features.on("canvas")) try it.register("ztk::canvas", @import("canvas/editor.zig").cmdCanvas);
    try it.register("ztk::draw", @import("drawcmd.zig").cmdDraw);
    try it.register("ztk::priv::gameview", @import("game/game.zig").cmdView);
    try it.register("ztk::tray", @import("tray.zig").cmdTray);
    try it.register("ztk::taskbar", @import("taskbar.zig").cmdTaskbar);
    try it.register("ztk::recent", @import("recent.zig").cmdRecent);
    try it.register("ztk::share::sheet", @import("share.zig").cmdSheet);
    try it.register("ztk::hotkey", @import("hotkey.zig").cmdHotkey);
    try it.register("ztk::shortcut", @import("shortcut.zig").cmdShortcut);
    try it.register("ztk::priv::shortcut", @import("shortcut.zig").cmdFire);
    try @import("document.zig").register(it);
    try @import("documents.zig").register(it);
    try it.register("tkdnd::drop_target", @import("dnd.zig").cmdDropTarget);
    try it.register("ztk::dnd", @import("dnd.zig").cmdDnd);
    try it.register("ztk::keyboard", @import("osk/keyboard.zig").cmdKeyboard);
    try it.register("ztk::has", @import("tray.zig").cmdHas);
    try it.register("ztk::lamplight", @import("lamplight.zig").cmd);
    try it.register("ztk::platform", @import("wm.zig").cmdPlatform);
    try it.register("ztk::mac::dockmenu", @import("macapi.zig").cmdDockMenu);
    try it.register("ztk::mac::tabbing", @import("macapi.zig").cmdTabbing);
    try it.register("ztk::mac::titlebar", @import("macapi.zig").cmdTitlebar);
    try it.register("ztk::titlebar", @import("titlebar_content.zig").cmdTitlebar);
    try it.register("ztk::mac::lookup", @import("macapi.zig").cmdLookup);
    try it.register("ztk::win::backdrop", @import("winapi.zig").cmdBackdrop);
    try it.register("ztk::win::fileassoc", @import("winapi.zig").cmdFileAssoc);
    try it.register("ztk::win::jumplist", @import("winapi.zig").cmdJumpList);
    try it.register("ztk::win::thumbbar", @import("winapi.zig").cmdThumbBar);
    try it.register("ztk::limit", cmdLimit);
    try @import("snapshot.zig").register(it);
    try @import("inject.zig").register(it);
    try @import("spell.zig").register(it);
    try @import("debug.zig").register(it);
    try @import("pdfview.zig").register(it);
    try it.register("interp", cmdInterp);
    // `load {} Tk`. It takes the place of the `load` of ztcl with no
    // loader of C packages (the capability package), and passes the
    // other loads to it. The loader of C packages (cext) stays.
    if (@import("tkload.zig").replaces(it)) try it.register("load", @import("tkload.zig").cmdLoad);
    try it.register("::ztk::priv::safeload", @import("tkload.zig").cmdSafeLoad);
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
    try bind.registerEvents(app);
    try focus.register(app);
    try @import("complete.zig").register(app);
    try button.register(app);
    try @import("widgets/check.zig").register(app);
    try @import("widgets/labelframe.zig").register(app);
    try @import("widgets/message.zig").register(app);
    try @import("widgets/badge.zig").register(app);
    try @import("widgets/chart/chart.zig").register(app);
    try @import("widgets/scale.zig").register(app);
    try @import("widgets/scrollbar.zig").register(app);
    try @import("widgets/listbox.zig").register(app);
    if (comptime features.on("text")) try @import("widgets/text.zig").register(app);
    try @import("widgets/paned.zig").register(app);
    if (comptime features.on("terminal")) try @import("term/widget.zig").register(app);
    if (comptime features.on("webview")) try @import("webview/widget.zig").register(app);
    try @import("widgets/menu.zig").register(app);
    try @import("widgets/menubutton.zig").register(app);
    try entry.register(app);
    @import("widgets/keydict.zig").load(app);
    try @import("widgets/spinbox.zig").register(app);
    try @import("ttk/widgets.zig").register(app);
    try @import("ttk/range.zig").register(app);
    try @import("ttk/toggleswitch.zig").register(app);
    try @import("ttk/combobox.zig").register(app);
    try @import("widgets/textmenu.zig").register(app);
    if (comptime features.on("notebook")) try @import("ttk/notebook.zig").register(app);
    if (comptime features.on("treeview")) try @import("ttk/treeview.zig").register(app);
    try it.register("font", @import("fontcmd.zig").cmdFont);
    try it.register("option", @import("optiondb.zig").cmdOption);
    try it.register("ztk::priv::optionset", @import("optiondb.zig").cmdOptionSet);
    try @import("fontcmd.zig").init(app);
    try it.register("clipboard", @import("clipboard.zig").command);
    try it.register("ztk::priv::sel::serial", @import("clipboard.zig").cmdSerial);
    try it.register("ztk::priv::sel::clipboardLost", @import("clipboard.zig").cmdLost);
    try it.register("ztk::priv::appname", @import("wm.zig").cmdAppName);
    try it.register("ztk::priv::display", @import("clipboard.zig").cmdDisplay);
    if (comptime features.on("canvas")) {
        try @import("canvas/canvas.zig").register(app);
    } else try it.register("image", @import("image.zig").cmdImage);
    try it.register("ztk::photo", @import("photo_ops.zig").command);
    try it.register("ztk::priv::imageerror", @import("image.zig").cmdImageError);
    try it.register("ztk::priv::testimages", @import("image.zig").cmdTestImages);
    try it.register("ztk::priv::testobjconfig", @import("widgets/testobj.zig").command);
    try @import("testcmds.zig").register(it);
    try it.register("ztk::priv::photostringmatch", @import("image.zig").cmdPhotoStringMatch);
    try it.register("tk", wm.cmdTk);
    try it.register("ztk::priv::attribtable", @import("attribtable.zig").cmdAttribtable);
    try it.register("ztk::priv::tk_pkgconfig", @import("pkgconfig.zig").cmdPkgconfig);
    try @import("bundle/getjob.zig").register(it);
    app.root = try widget.makeNode(app, &toplevel.root_class, ".", null);
    try toplevel.register(app);
    // The title of a window with no `wm title` is the name of the app, as
    // in wish.
    const win = if (app.guest) |*g| &g.win else try app.platform.createWindow(.{ .dark = app.env.dark, .title = app.app_name });
    win.user = app.root;
    app.window = win;
    app.root.?.data = win;
    app.root.?.mapped = true;
    app.root.?.has_window = true;
    wm.restackTop(app, app.root.?, true);
    app.root.?.geom = .{ .w = win.size.w, .h = win.size.h };
    try @import("dialogs.zig").register(app);
    try @import("native/command.zig").register(app);
    try mountTkLibrary(it);
    try it.register("ztk::priv::define", cmdDefine);
    _ = try it.eval(lazy_tk.script);
    _ = try it.eval(@import("ttk/combobox.zig").library);
    // `package require tcltest` loads the tcltest of `ztcl test`, the
    // commands that a test file uses (ztk#757).
    // The table gets the script here: `package ifneeded` needs the
    // capability package, which the ztk library does not turn on.
    const p = try it.alloc().create(ztcl.pkg.Pkg);
    p.* = .{};
    // The script provides 2.6.0 under Tcl 9 and 2.5.9 under Tcl 8.6.
    try p.needed.append(it.alloc(), .{ .{ .str = if (it.tcl9()) "2.6.0" else "2.5.9" }, .{ .str = ztcl.testcmd.tcltest } });
    try it.pkg.table.put(it.alloc(), "tcltest", p);
}

/// The files of `tk_library` (ztk#1063): the console of ztk, which a
/// script that makes the console as wish does sources from the folder.
const tk_library_files = [_]ztcl.zipwrite.Entry{
    .{ .name = "tk/console.tcl", .data = @embedFile("library/tklib/console.tcl") },
};

/// Mounts the files of `tk_library` at `//zipfs:/lib/tk` in the interp
/// and sets `tk_library` to that folder, as `tcl_library` names the
/// files of Tcl. An interp that has the mount keeps it.
fn mountTkLibrary(it: *ztcl.Interp) !void {
    const zip = try ztcl.zipwrite.write(it.alloc(), &tk_library_files, false);
    ztcl.vfs.mountBytes(it, "lib", "", zip) catch |e| switch (e) {
        error.InUse => {},
        else => return e,
    };
    try it.setVar("::tk_library", .{ .str = "//zipfs:/lib/tk" });
}

/// `ztk::limit ?-compute units? ?-memory bytes? script`: runs the script in
/// the frame of the caller with a lower compute limit and memory limit. A
/// child interpreter gets the limits of its caller, so
/// `ztk::limit -compute 1000 {interp eval c $text}` bounds the child. The
/// compute units that the script used count against the limit of the caller, and
/// the old memory limit comes back at the end. A script inside cannot
/// catch the end of its limit, and the caller of `ztk::limit` can.
pub fn cmdLimit(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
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
        } else return options.failCode(it, "TCL LOOKUP INDEX option", o, "bad option \"{s}\": must be -compute or -memory", .{o});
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
/// The commands of Tk that fail once the main window is gone. Tk puts a
/// command in place of each, which gives the message below; the commands
/// of Tcl, `update` among them, go on (window.test 2.12).
const dead_names = [_][]const u8{ "bell", "bind", "bindtags", "clipboard", "destroy", "event", "focus", "font", "grab", "grid", "image", "lower", "option", "pack", "place", "raise", "selection", "send", "tk", "tkwait", "winfo", "wm", "button", "canvas", "checkbutton", "entry", "frame", "label", "labelframe", "listbox", "menu", "menubutton", "message", "panedwindow", "radiobutton", "scale", "scrollbar", "spinbox", "text", "toplevel" };

/// The main window is destroyed: the commands of Tk fail from now on.
pub fn appDestroyed(app: *App) void {
    for (dead_names) |n| {
        if (app.it.findCommand(n) != null) app.it.register(n, cmdDead) catch {};
    }
}

fn cmdDead(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    // Tk 9.1 says "cannot" (TkDeadAppObjCmd of tkCmds.c).
    const word = if (it.tcl9()) "cannot" else "can't";
    return it.fail("{s} invoke \"{s}\" command: application has been destroyed", .{ word, try it.str(argv[0]) });
}

fn cmdExit(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len > 2) return it.wrongArgs("exit ?returnCode?");
    const code: i64 = if (argv.len == 2) try it.int(argv[1]) else 0;
    const f = app.on_exit orelse return it.fail("exit is not available here", .{});
    // As the exit handler of Tk, the first exit destroys the windows, so
    // their Destroy bindings run. An exit in one of them ends the process
    // with its own code (window.test 2.9 and 2.11).
    if (!app.exiting) if (app.root) |root| if (root.alive()) {
        app.exiting = true;
        if (app.before_exit) |b| b();
        widget.destroy(root);
    };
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

const winfo_options = "cells, children, class, colormapfull, depth, geometry, height, id, ismapped, manager, name, parent, pointerx, pointery, pointerxy, reqheight, reqwidth, rootx, rooty, screen, screencells, screendepth, screenheight, screenwidth, screenmmheight, screenmmwidth, screenvisual, server, toplevel, viewable, visual, visualid, vrootheight, vrootwidth, vrootx, vrooty, width, x, y, atom, atomname, containing, interps, pathname, exists, fpixels, pixels, rgb, or visualsavailable";
/// Tk 9.1 adds `isdark` after `y`.
const winfo_options9 = "cells, children, class, colormapfull, depth, geometry, height, id, ismapped, manager, name, parent, pointerx, pointery, pointerxy, reqheight, reqwidth, rootx, rooty, screen, screencells, screendepth, screenheight, screenwidth, screenmmheight, screenmmwidth, screenvisual, server, toplevel, viewable, visual, visualid, vrootheight, vrootwidth, vrootx, vrooty, width, x, y, isdark, atom, atomname, containing, interps, pathname, exists, fpixels, pixels, rgb, or visualsavailable";

pub const Winfo = enum { children, exists, parent, class, name, toplevel, manager, x, y, width, height, reqwidth, reqheight, rootx, rooty, ismapped, viewable, geometry, rgb, cells, colormapfull, depth, id, pointerx, pointery, pointerxy, screen, screencells, screendepth, screenheight, screenwidth, screenmmheight, screenmmwidth, screenvisual, server, visual, visualid, vrootheight, vrootwidth, vrootx, vrooty, atom, atomname, containing, interps, pathname, fpixels, pixels, visualsavailable, isdark };

/// The subcommand of `winfo` that a word names: the name, or a start of
/// one name only, as in Tk.
fn winfoSub(word: []const u8, tcl9: bool) error{ Ambiguous, Bad }!Winfo {
    if (std.meta.stringToEnum(Winfo, word)) |w| if (w != .isdark or tcl9) return w;
    var found: ?Winfo = null;
    inline for (@typeInfo(Winfo).@"enum".field_names) |name| {
        // Tk 8.6 has no `isdark`.
        const known = tcl9 or !std.mem.eql(u8, name, "isdark");
        if (known and word.len > 0 and std.mem.startsWith(u8, name, word)) {
            if (found != null) return error.Ambiguous;
            found = @field(Winfo, name);
        }
    }
    return found orelse if (word.len == 0) error.Ambiguous else error.Bad;
}

/// The size of the screen that `winfo` gives: the size of `--size`,
/// or the screen of the backend (ztk#1482), or else the size of a
/// common monitor, or the root window when it is larger.
pub fn screenSize(app: *App) geom.Size {
    if (app.screen_size) |s| return s;
    if (app.platform.screenSize()) |s| if (s.w > 0 and s.h > 0) return s;
    var s: geom.Size = .{ .w = 1920, .h = 1080 };
    if (app.root) |r| {
        s.w = @max(s.w, r.geom.w);
        s.h = @max(s.h, r.geom.h);
    }
    return s;
}

/// The words after `-displayof window`, for the subcommands of winfo
/// that take that option.
/// The words after `-displayof WINDOW`, or a unique prefix of it such as
/// `-d`, as Tk reads them. WINDOW must be a widget.
fn afterDisplayof(it: *ztcl.Interp, words: []const Value) ztcl.Error![]const Value {
    if (words.len < 2) return words;
    const w0 = try it.str(words[0]);
    if (w0.len < 2 or !std.mem.startsWith(u8, "-displayof", w0)) return words;
    const p = try it.str(words[1]);
    if (App.of(it).find(p) == null) return options.badWindow(it, p);
    return words[2..];
}

/// A number of Tcl: decimal, or hexadecimal with 0x.
fn parseId(text: []const u8) ?i64 {
    const t = std.mem.trim(u8, text, " \t");
    if (std.mem.startsWith(u8, t, "0x") or std.mem.startsWith(u8, t, "0X")) return std.fmt.parseInt(i64, t[2..], 16) catch null;
    return std.fmt.parseInt(i64, t, 10) catch null;
}

pub fn cmdWinfo(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return it.wrongArgs("winfo option ?arg?");
    const sub = try it.str(argv[1]);
    const which = winfoSub(sub, it.tcl9()) catch |e| {
        const what = if (e == error.Ambiguous) "ambiguous" else "bad";
        if (it.tcl9()) return options.failCode(it, "TCL LOOKUP INDEX option", sub, "{s} option \"{s}\": must be " ++ winfo_options9, .{ what, sub });
        return options.failCode(it, "TCL LOOKUP INDEX option", sub, "{s} option \"{s}\": must be " ++ winfo_options, .{ what, sub });
    };
    if (which == .rgb) {
        // `winfo rgb window color`: the color as three 16-bit values.
        if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"winfo rgb window colorName\"", .{});
        const p = try it.str(argv[2]);
        if (app.lookup(p) == null) return options.badWindow(it, p);
        const name = try it.str(argv[3]);
        const c = geom.Color.parseTk(name) orelse return options.colorError(it, name);
        const vals = [_]Value{ .{ .int = @as(i64, c.r) * 257 }, .{ .int = @as(i64, c.g) * 257 }, .{ .int = @as(i64, c.b) * 257 } };
        return try ztcl.value.newList(it.alloc(), &vals);
    }
    const a0 = it.alloc();
    switch (which) {
        .fpixels, .pixels => {
            if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"winfo {s} window number\"", .{sub});
            const p = try it.str(argv[2]);
            if (app.lookup(p) == null) return options.badWindow(it, p);
            const t = std.mem.trim(u8, try it.str(argv[3]), " ");
            const fpx = options.parseFPixels(t, app.scaling) orelse return options.failPixels(it, null, t, false);
            if (which == .fpixels) return .{ .double = fpx };
            return .{ .int = options.parsePixels(t, app.scaling).? };
        },
        .containing => {
            const rest = try afterDisplayof(it, argv[2..]);
            if (rest.len != 2) return it.wrongArgs("winfo containing ?-displayof window? rootX rootY");
            const rx = try it.int(rest[0]);
            const ry = try it.int(rest[1]);
            if (menudraw.menuAtRoot(app, rx, ry)) |m| return .{ .str = try a0.dupe(u8, m.path) };
            const h = dispatch.widgetAtRoot(app, rx, ry) orelse return Value.empty;
            return .{ .str = try a0.dupe(u8, h.widget.path) };
        },
        .interps => {
            const rest = try afterDisplayof(it, argv[2..]);
            if (rest.len != 0) return it.wrongArgs("winfo interps ?-displayof window?");
            // On a shared display, the names of each app on it.
            if (app.shared_display != null) return it.eval("::ztk::priv::display names");
            // The name of `tk appname`, which a script can change.
            const name: ztcl.Value = it.eval("set ::ztk::priv::tkstate(appname)") catch .{ .str = try a0.dupe(u8, app.app_name) };
            return try ztcl.value.newList(a0, &.{name});
        },
        .atom => {
            const rest = try afterDisplayof(it, argv[2..]);
            if (rest.len != 1) return it.wrongArgs("winfo atom ?-displayof window? name");
            // The predefined atoms of X11 have their numbers, and each
            // other name gets the next number.
            return .{ .int = app.atoms.intern(app.gpa, try it.str(rest[0])) catch return it.memError() };
        },
        .atomname, .pathname => {
            const rest = try afterDisplayof(it, argv[2..]);
            if (rest.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"winfo {s} ?-displayof window? id\"", .{sub});
            const id = try it.str(rest[0]);
            if (which == .pathname) {
                var wi = app.widgets.valueIterator();
                while (wi.next()) |w| {
                    const mine = try std.fmt.allocPrint(a0, "0x{x}", .{widget.windowId(w.*)});
                    if (std.mem.eql(u8, mine, id)) return .{ .str = try a0.dupe(u8, w.*.path) };
                }
                // An id is a number, as a window id of X11.
                if (parseId(id) == null) return idError(it, id);
                return options.failCode(it, "TK LOOKUP WINDOW", id, "window id \"{s}\" {s} in this application", .{ id, options.notExist(it) });
            }
            const n = parseId(id) orelse return idError(it, id);
            const nm = app.atoms.name(n) orelse return it.failWords(&.{ "TK", "LOOKUP", "ATOM", id }, "no atom exists with id \"{s}\"", .{id});
            return .{ .str = try a0.dupe(u8, nm) };
        },
        .visualsavailable => {
            if (argv.len != 3 and argv.len != 4) return it.wrongArgs("winfo visualsavailable window ?includeids?");
            const p = try it.str(argv[2]);
            if (app.lookup(p) == null) return options.badWindow(it, p);
            // With includeids, each visual has its id, the id of `winfo visualid`.
            if (argv.len == 4) {
                const word = try it.str(argv[3]);
                if (!std.mem.eql(u8, word, "includeids")) return it.fail("bad argument \"{s}\": must be includeids", .{word});
                return try ztcl.value.newList(a0, &.{ .{ .str = "truecolor 24 0x21" }, .{ .str = "directcolor 24 0x22" }, .{ .str = "truecolor 32 0x23" } });
            }
            return try ztcl.value.newList(a0, &.{ .{ .str = "truecolor 24" }, .{ .str = "directcolor 24" }, .{ .str = "truecolor 32" } });
        },
        else => {},
    }
    if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"winfo {s} window\"", .{sub});
    const path = try it.str(argv[2]);
    if (which == .exists) return .{ .int = @intFromBool(app.find(path) != null) };
    // `wish` answers for a widget that is being deleted, and `exists` gives 0.
    const w = app.lookup(path) orelse return options.badWindow(it, path);
    return winfoOf(w, which);
}

/// The value of `winfo WHICH` of the widget `w`, for a subcommand that
/// takes only the window: the core of `winfo` and of the typed calls of
/// the native API (`winfoCall`).
pub fn winfoOf(w: *widget.Widget, which: Winfo) ztcl.Error!Value {
    const app = w.app;
    const it = app.it;
    const a = it.alloc();
    if (!w.alive()) switch (which) {
        .manager => if (w.manager == null) return .{ .str = w.last.manager },
        .ismapped => return .{ .int = @intFromBool(w.last.mapped) },
        .viewable => return .{ .int = @intFromBool(w.last.viewable) },
        else => {},
    };
    // A menu is a window of its own, at its place on the screen.
    if (w.class == &menu_w.class) if (menudraw.screenBox(w)) |r| switch (which) {
        .x, .rootx => return .{ .int = r.x },
        .y, .rooty => return .{ .int = r.y },
        .width => return .{ .int = r.w },
        .height => return .{ .int = r.h },
        .geometry => return .{ .str = try std.fmt.allocPrint(a, "{d}x{d}+{d}+{d}", .{ r.w, r.h, r.x, r.y }) },
        else => {},
    };
    switch (which) {
        // Tk 9.1: 1 when the window shows the dark scheme.
        // On Windows the -appearance of the toplevel decides, and auto
        // is light (wm.n of Tk 9.1).
        .isdark => {
            if (std.mem.eql(u8, @import("wm.zig").windowingOf(app), "win32")) {
                const top = w.toplevel();
                return .{ .int = @intFromBool(std.mem.eql(u8, app.wmOf(top).prop("-appearance"), "dark")) };
            }
            return .{ .int = @intFromBool(w.dark()) };
        },
        // A widget of a live handle exists.
        .exists => return .{ .int = 1 },
        .rgb, .fpixels, .pixels, .containing, .interps, .atom, .atomname, .pathname, .visualsavailable => unreachable,
        .cells, .screencells => return .{ .int = 256 },
        .colormapfull => return .{ .int = 0 },
        // Tk on Windows gives 32 bits and the visual 0x0 (ztk#2400).
        .depth => return .{ .int = if (std.mem.eql(u8, @import("wm.zig").windowingOf(app), "win32") or frame.visualOf(w) == .true_color_32) 32 else 24 },
        .screendepth => return .{ .int = if (std.mem.eql(u8, @import("wm.zig").windowingOf(app), "win32")) 32 else 24 },
        .id => {
            // `winfo id` makes the window, as in generic/tkCmds.c of Tk
            // 8.6.16 (#1105).
            w.has_window = true;
            return .{ .str = try std.fmt.allocPrint(a, "0x{x}", .{widget.windowId(w)}) };
        },
        .pointerx, .pointery, .pointerxy => {
            // The pointer is in the coordinates of the toplevel of the
            // widget under it.
            const under = app.dispatch.hover orelse app.root orelse return .{ .int = -1 };
            const off = wm.rootOffset(app, under.toplevel());
            const p: geom.Point = .{ .x = app.dispatch.pointer.x +| off.x, .y = app.dispatch.pointer.y +| off.y };
            if (which == .pointerx) return .{ .int = p.x };
            if (which == .pointery) return .{ .int = p.y };
            return try ztcl.value.newList(a, &.{ .{ .int = p.x }, .{ .int = p.y } });
        },
        .screen => return .{ .str = ":0.0" },
        .server => return .{ .str = "ztk" },
        .screenvisual => return .{ .str = "truecolor" },
        .visual => return .{ .str = if (frame.directColor(w)) "directcolor" else "truecolor" },
        .visualid => return .{ .str = if (std.mem.eql(u8, @import("wm.zig").windowingOf(app), "win32")) "0x0" else switch (frame.visualOf(w)) {
            .direct_color => "0x22",
            .true_color_32 => "0x23",
            else => "0x21",
        } },
        .screenwidth, .vrootwidth => return .{ .int = screenSize(app).w },
        .screenheight, .vrootheight => return .{ .int = screenSize(app).h },
        .vrootx, .vrooty => return .{ .int = 0 },
        .screenmmwidth, .screenmmheight => {
            const px: f64 = @floatFromInt(if (which == .screenmmwidth) screenSize(app).w else screenSize(app).h);
            return .{ .int = @intFromFloat(@round(px / app.scaling / 72.0 * 25.4)) };
        },
        .children => {
            var items: std.ArrayList(Value) = .empty;
            for (w.children.items) |c| if (!c.sealed) try items.append(a, .{ .str = try a.dupe(u8, c.path) });
            return ztcl.value.wrapList(a, items.items);
        },
        .parent => return if (w.parent) |p| .{ .str = try a.dupe(u8, p.path) } else Value.empty,
        .class => return .{ .str = try a.dupe(u8, w.tk_class) },
        // The main window has the name of `tk appname`, which a script
        // can change.
        .name => {
            if (w.parent == null) return it.eval("set ::ztk::priv::tkstate(appname)") catch .{ .str = try a.dupe(u8, app.app_name) };
            return .{ .str = try a.dupe(u8, w.name()) };
        },
        // A child whose parent was deleted first has no toplevel, as in `wish`.
        .toplevel => return if (w.parent == null and !w.isToplevel()) Value.empty else .{ .str = try a.dupe(u8, w.toplevel().path) },
        .x, .y => {
            const o: geom.Point = if (w.isToplevel()) wm.placeOnScreen(app, w) else .{ .x = w.geom.x, .y = w.geom.y };
            return .{ .int = if (which == .x) o.x else o.y };
        },
        .width => return .{ .int = w.geom.w },
        .height => return .{ .int = w.geom.h },
        .reqwidth, .reqheight => {
            app.ensureStyle(w);
            @import("layout.zig").measureNow(w);
            return .{ .int = if (which == .reqwidth) w.req.w else w.req.h };
        },
        .rootx, .rooty => {
            // The offsets in the toplevel, then the place of the toplevel
            // on the screen.
            var v: i32 = 0;
            var x: ?*widget.Widget = w;
            while (x) |p| : (x = p.parent) {
                if (p.isToplevel()) {
                    const o = wm.screenOrigin(app, p, true);
                    v +|= if (which == .rootx) o.x else o.y;
                    break;
                }
                v +|= if (which == .rootx) p.geom.x else p.geom.y;
            }
            return .{ .int = v };
        },
        // A withdrawn or iconic toplevel is not mapped, as in Tk.
        // A menu is on the screen while it is posted, as in Tk (its own
        // window); a menu that is not posted is not.
        .ismapped => {
            if (w.class == &menu_w.class) return .{ .int = @intFromBool(menu_w.data(w).posted) };
            // A new toplevel maps when the event loop is idle, as in Tk.
            if (w.isToplevel() and !app.wmOf(w).map_seen) return .{ .int = 0 };
            // A widget in a withdrawn or iconic toplevel is not mapped (place.test 8.1).
            const top = w.toplevel();
            const off = app.wmOf(top).withdrawn or wm.iconicNow(app, top);
            // The content of a container that `pack forget` took away is
            // not mapped, also before the next layout. A window embedded
            // in a text stays mapped with its content (textWind-16.4).
            var x: *widget.Widget = w;
            while (x.mapped and x != top) {
                if (x.cfg_mapped and x.manager == &@import("widgets/textembed.zig").manager) return .{ .int = 1 };
                x = x.parent orelse break;
            }
            return .{ .int = @intFromBool(x.mapped and !off) };
        },
        .viewable => {
            if (w.class == &menu_w.class) return .{ .int = @intFromBool(menu_w.data(w).posted) };
            var x: ?*widget.Widget = w;
            while (x) |p| : (x = p.parent) {
                if (!p.mapped) return .{ .int = 0 };
                if (p.isToplevel()) return .{ .int = @intFromBool(!app.wmOf(p).withdrawn and !wm.iconicNow(app, p)) };
            }
            return .{ .int = @intFromBool(!app.wm.withdrawn) };
        },
        .geometry => {
            // A toplevel that was never on the screen is at +0+0, as in Tk.
            const o: geom.Point = if (w.isToplevel() and app.wmOf(w).map_seen) wm.placeOnScreen(app, w) else .{ .x = w.geom.x, .y = w.geom.y };
            return .{ .str = try std.fmt.allocPrint(a, "{d}x{d}+{d}+{d}", .{ w.geom.w, w.geom.h, o.x, o.y }) };
        },
        .manager => return .{ .str = if (w.manager) |m| m.name else if (w.isToplevel()) "wm" else "" },
    }
}

/// The typed function of `winfo WHICH` with the result type `R`: an int,
/// a bool, or a text in the arena of the interp (src/api/calls.zig).
pub fn winfoCall(comptime which: Winfo, comptime R: type) fn (*widget.Widget) ztcl.Error!R {
    return struct {
        fn f(w: *widget.Widget) ztcl.Error!R {
            const it = w.app.it;
            const v = try winfoOf(w, which);
            return switch (R) {
                i64 => it.int(v),
                bool => (try it.int(v)) != 0,
                []const u8 => it.str(v),
                else => @compileError("winfoCall: no result " ++ @typeName(R)),
            };
        }
    }.f;
}

// ---- raise and lower ----

pub fn cmdRaise(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return restack(it, argv, true);
}

pub fn cmdLower(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return restack(it, argv, false);
}

/// `raise window ?aboveThis?` and `lower window ?belowThis?`: move the
/// widget in the stacking order of its siblings, which is the order of
/// the children of the parent. The paint draws the children in that
/// order, so the last one is on top. A reference widget stands for its
/// ancestor that is a sibling of the widget. A toplevel moves in the stacking order of the display (`wm.restackTop`).
fn restack(it: *ztcl.Interp, argv: []const Value, up: bool) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    const word = if (up) "raise" else "lower";
    if (argv.len != 2 and argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} window ?{s}?\"", .{ word, if (up) "aboveThis" else "belowThis" });
    const p = try it.str(argv[1]);
    const w = app.find(p) orelse return options.badWindow(it, p);
    var ref: ?*widget.Widget = null;
    if (argv.len == 3) {
        const rp = try it.str(argv[2]);
        ref = app.find(rp) orelse return options.badWindow(it, rp);
    }
    // A toplevel goes to the top or the bottom of the stacking order of
    // the display.
    if (w.isToplevel()) {
        // Tk on Windows makes the window of the system to move it, so a
        // new toplevel maps at once (wm-attributes-1.5.2); its Map event
        // waits for the event loop, as in `update idletasks`.
        if (std.mem.eql(u8, wm.windowingOf(app), "win32") and !w.mapped and !app.wmOf(w).withdrawn and app.wmOf(w).embed == null and app.wmOf(w).embed_remote == null) {
            @import("layout.zig").mapTop(w);
            const held = app.hold_maps;
            app.hold_maps = true;
            _ = app.frame(w) catch |e| app.frameError(e);
            app.hold_maps = held;
            // A binding of <Configure> or <Map> can destroy the window.
            if (!w.alive()) return Value.empty;
            if (app.maps_held) {
                app.maps_held = false;
                w.dirty.layout = true;
                app.requestFrame();
            }
        }
        // A reference in another toplevel stands for that toplevel.
        if (ref) |r| if (r.toplevel() != w) {
            wm.restackNextTo(app, w, r.toplevel(), up) catch return it.memError();
            return Value.empty;
        };
        wm.restackTop(app, w, up);
        return Value.empty;
    }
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

/// The error of an id of `winfo atomname` and `winfo pathname` that is no
/// integer, as wish 8.6 and 9.1 give it: a decimal integer too large for
/// a long is an overflow, and each other word is no number.
fn idError(it: *ztcl.Interp, id: []const u8) ztcl.Error {
    const digits = if (id.len > 0 and (id[0] == '-' or id[0] == '+')) id[1..] else id;
    var all = digits.len > 0;
    for (digits) |ch| all = all and std.ascii.isDigit(ch);
    if (all) return it.failWords(&.{ "ARITH", "IOVERFLOW", "integer value too large to represent" }, "integer value too large to represent", .{});
    return it.failCode("TCL VALUE NUMBER", "expected integer but got \"{s}\"", .{id});
}

// ---- the procs of tk.tcl, defined at their first call (ztk#2449) ----
//
// Each interp with Tk evaluated all of tk.tcl, and its 115 procs at the
// top level cost a child about 0.3 MB, though a small program calls few
// of them. At compile time each such `proc` statement becomes a stub in
// its place: `proc NAME args {::ztk::priv::define NAME; tailcall NAME
// {*}$args}`. The first call evaluates the statement of tk.tcl, which
// replaces the stub, and the tail call runs the real proc in the frame
// of the stub, so `uplevel 1` and `upvar 1` reach the caller. Tk loads
// its library on demand in the same way, through tclIndex. The rest of
// tk.tcl (the namespaces, the variables, the bindings) stays as it was.
// A proc whose body a later line reads with `info body` stays as it was.

const LazyTk = struct {
    script: []const u8,
    names: []const []const u8,
    texts: []const []const u8,
};

const lazy_tk: LazyTk = blk: {
    @setEvalBranchQuota(50_000_000);
    const src = @embedFile("library/tk.tcl");
    // The places after each `info body `, found once: a search of the
    // whole text for each proc took 89 s of each compile (ztk#2506).
    const reader = "info body ";
    var readers: []const usize = &.{};
    for (src, 0..) |c, at| {
        if (c == reader[0] and std.mem.startsWith(u8, src[at..], reader)) readers = readers ++ .{at + reader.len};
    }
    var out: []const u8 = "";
    var names: []const []const u8 = &.{};
    var texts: []const []const u8 = &.{};
    var i: usize = 0;
    var copied: usize = 0;
    while (i < src.len) {
        const at_line = i == 0 or src[i - 1] == '\n';
        if (at_line and src[i] == 'p' and std.mem.startsWith(u8, src[i..], "proc ")) {
            const end = procEnd(src, i);
            const name_end = std.mem.indexOfScalarPos(u8, src, i + 5, ' ').?;
            const name = src[i + 5 .. name_end];
            const eager = for (readers) |at| {
                if (std.mem.startsWith(u8, src[at..], name)) break true;
            } else false;
            if (!eager) {
                out = out ++ src[copied..i] ++ "proc " ++ name ++ " args {::ztk::priv::define " ++ name ++ "; tailcall " ++ name ++ " {*}$args}";
                names = names ++ .{name};
                texts = texts ++ .{src[i..end]};
                copied = end;
            }
            i = end;
            continue;
        }
        i += 1;
    }
    out = out ++ src[copied..];
    break :blk .{ .script = out, .names = names, .texts = texts };
};

/// The end of the `proc` statement at START of SRC: the newline after
/// it, where the braces are balanced. A backslash quotes the next byte.
fn procEnd(src: []const u8, start: usize) usize {
    var depth: usize = 0;
    var i = start;
    while (i < src.len) : (i += 1) {
        switch (src[i]) {
            '\\' => i += 1,
            '{' => depth += 1,
            '}' => depth -= 1,
            '\n' => if (depth == 0) return i,
            else => {},
        }
    }
    return src.len;
}

/// `::ztk::priv::define NAME`: evaluates the `proc` statement of tk.tcl
/// for NAME, in place of its stub.
fn cmdDefine(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::define name");
    const name = try it.str(argv[1]);
    for (lazy_tk.names, lazy_tk.texts) |n, text| {
        if (std.mem.eql(u8, n, name)) {
            _ = try it.eval(text);
            return .{ .str = "" };
        }
    }
    return it.fail("no proc \"{s}\" in tk.tcl", .{name});
}

test "lazy tk.tcl: each top-level proc but sendImpl has a stub" {
    try std.testing.expect(lazy_tk.names.len > 100);
    for (lazy_tk.names, lazy_tk.texts) |n, text| {
        try std.testing.expect(std.mem.startsWith(u8, text, "proc " ++ ""));
        try std.testing.expect(std.mem.indexOf(u8, text, n) != null);
        try std.testing.expect(!std.mem.eql(u8, n, "::ztk::priv::sendImpl"));
    }
}
