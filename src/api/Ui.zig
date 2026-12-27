//! The app of the Zig API: an interpreter, a backend, and an `App`.
//!
//! `Ui` must stay at its address from `init` to `deinit`: each `Widget`
//! points to it. The names of the widgets and of the callbacks live in
//! the arena of the `Ui`, so a handle stays valid memory until `deinit`.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("../app.zig").App;
const backend = @import("../backend.zig");
const Backend = backend.Backend;
const Platform = @import("../platform/platform.zig").Platform;
const types = @import("types.zig");
const event = @import("event.zig");
const Widget = @import("Widget.zig");
const Var = @import("Var.zig").Var;
const Value = ztcl.Value;
const Error = types.Error;

const Ui = @This();

gpa: std.mem.Allocator,
/// The names of the widgets and of the callbacks.
arena: std.heap.ArenaAllocator,
it: ztcl.Interp,
app: *App,
/// The backend that `init` opened, when the caller gave none.
own: ?Backend = null,
next_name: u32 = 0,
/// The count of the variables of `variable`, for their names.
next_var: u32 = 0,
/// The callbacks that live as Tcl commands.
holds: std.ArrayList(*Hold) = .empty,
/// The count of the callback commands made: the number of the next name.
cb_count: u64 = 0,
/// The io of `init`, for the file of `screenshot`.
io: ?std.Io = null,
/// `ZTK_SCREENSHOT=FILE` of the environment of `init`, in the arena:
/// `run` writes the frame of the main window to FILE and returns.
screenshot: ?[]const u8 = null,

/// A callback that lives as a Tcl command: its data and how to free it.
pub const Hold = struct {
    data: *anyopaque,
    free: *const fn (std.mem.Allocator, *anyopaque) void,
    ui: *Ui = undefined,
    /// The command of the command value, whose ctx is the hold.
    cmd: ?*ztcl.interp.Command = null,
};

/// Frees the hold of the command value whose text is `text`, as
/// `unwatch` ends a watch (ztk#2366). A copy of the value that a script
/// keeps then calls nothing.
pub fn release(ui: *Ui, text: []const u8) void {
    for (ui.holds.items, 0..) |h, i| {
        const c = h.cmd orelse continue;
        if (!std.mem.eql(u8, c.name, text)) continue;
        _ = ui.holds.swapRemove(i);
        c.ctx = null;
        h.free(ui.gpa, h.data);
        ui.gpa.destroy(h);
        return;
    }
}

pub const Options = struct {
    io: std.Io,
    /// The environment of the process (`init.environ_map`): with no
    /// `platform`, `init` picks the backend of the system from it, as
    /// libztk does (src/backend.zig).
    environ_map: ?*const std.process.Environ.Map = null,
    /// No window on the screen: for tests and servers.
    headless: bool = false,
    /// A backend that the caller made.
    platform: ?Platform = null,
    /// The name of the program for a desktop on Linux: the app id of Wayland and
    /// the WM_CLASS of X11. With a file APP_ID.desktop in the system, the task
    /// bar shows the name and the icon of that file. It must live as long as
    /// the Ui. Only for a backend that `init` picks.
    app_id: []const u8 = "ztk",
    dark: bool = false,
    /// Turns on `ztk::webview`, a capability of the embedder: a page can
    /// reach the network and the files of its origin.
    webview: bool = false,
    /// The Tcl level of the script language: "8.6", "9.0", or "9.1". The
    /// default is "9.1", the level of the `ztk` program and of libztk, so
    /// a window has the same sizes in each language (ztk#2413). Null keeps
    /// the default of ztcl.
    tcl: ?[]const u8 = "9.1",
};

pub const InitError = error{ NoPlatform, BadTclLevel, OutOfMemory } || backend.Error || ztcl.Error;

pub fn init(ui: *Ui, gpa: std.mem.Allocator, opts: Options) !void {
    ui.* = .{ .gpa = gpa, .arena = .init(gpa), .it = undefined, .app = undefined };
    errdefer ui.arena.deinit();
    try ui.it.init(gpa);
    errdefer ui.it.deinit();
    if (opts.tcl) |text| {
        const v = ztcl.interp.TclVersion.parse(text) orelse return error.BadTclLevel;
        try ui.it.setTclVersion(v);
    }
    const platform = opts.platform orelse blk: {
        var env: backend.Env = if (opts.environ_map) |m| .fromMap(m) else .{};
        env.app_id = opts.app_id;
        if (opts.headless) env.headless = true;
        if (!env.headless and opts.environ_map == null) return error.NoPlatform;
        ui.own = try backend.open(gpa, env, false);
        break :blk ui.own.?.platform();
    };
    errdefer if (ui.own) |b| b.deinit();
    ui.app = try App.init(gpa, &ui.it, .{ .platform = platform, .dark = opts.dark, .io = opts.io, .render_mode = .inline_draw, .animations = false, .webview = opts.webview });
    ui.io = opts.io;
    if (opts.environ_map) |m| if (m.get("ZTK_SCREENSHOT")) |file| {
        ui.screenshot = try ui.arena.allocator().dupe(u8, file);
    };
}

pub fn deinit(ui: *Ui) void {
    ui.app.deinit();
    if (ui.own) |b| b.deinit();
    for (ui.holds.items) |h| {
        h.free(ui.gpa, h.data);
        ui.gpa.destroy(h);
    }
    ui.holds.deinit(ui.gpa);
    ui.it.deinit();
    ui.arena.deinit();
}

/// The main window, `.`.
pub fn root(ui: *Ui) Widget {
    return .{ .ui = ui, .path = "." };
}

/// The widget of a path, such as the path that `sceneCreate` gives.
/// `path` must stay valid while the widget is in use.
pub fn window(ui: *Ui, path: []const u8) Widget {
    return .{ .ui = ui, .path = path };
}

/// Runs the event loop until the main window closes. With
/// `ZTK_SCREENSHOT=FILE` in the environment of `init`, it runs the
/// pending events, writes the frame of the main window to FILE as a PNG
/// (`ztk::snapshot .`), and returns: a test gets the picture of a program
/// with no change to the program.
pub fn run(ui: *Ui) Error!void {
    if (ui.screenshot) |file| return ui.writeScreenshot(file);
    ui.app.run() catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else error.Refused;
}

fn writeScreenshot(ui: *Ui, file: []const u8) Error!void {
    try ui.update();
    const text = try ui.root().snapshot();
    const d = std.base64.standard.Decoder;
    const n = d.calcSizeForSlice(text) catch return error.Refused;
    const png = try ui.arena.allocator().alloc(u8, n);
    d.decode(png, text) catch return error.Refused;
    std.Io.Dir.cwd().writeFile(ui.io.?, .{ .sub_path = file, .data = png }) catch return error.Refused;
}

/// Runs the pending events and draws the frame, as `update` does.
pub fn update(ui: *Ui) Error!void {
    _ = try ui.call(&.{.{ .str = "update" }});
}

/// Sets the title of the main window.
pub fn title(ui: *Ui, text: []const u8) Error!void {
    _ = try ui.call(&.{ .{ .str = "wm" }, .{ .str = "title" }, .{ .str = "." }, .{ .str = text } });
}

/// The message of the last refused call. Valid until the next call.
pub fn lastError(ui: *Ui) []const u8 {
    return ui.it.str(ui.it.result) catch "";
}

/// Runs one Tk command. Each value is one word, with no substitution.
pub fn call(ui: *Ui, words: []const Value) Error!Value {
    return ui.it.callWords(words) catch |e| switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => error.Refused,
    };
}

/// Runs the call `C` of api/calls.zig on the app (`Widget.run`).
pub fn runCall(ui: *Ui, comptime C: type, args: anytype) Error!C.Result {
    return ui.root().run(C, args);
}

const calls = @import("calls.zig");

/// The drawing API (docs/dev/drawing-api.md), which `ztk.draw` gives:
/// `Path`, `Picture`, `Paint`, `Stroke`, and `Mat`.
const draw_api = @import("../draw/draw.zig");
pub const Draw = draw_api;

/// The picture with the name, which a canvas item of the type picture
/// shows (`-picture NAME`); the app makes an empty one when it has none.
/// Fill and stroke it with the calls of `draw.Picture`, then call
/// `pictureChanged`. The app owns the picture: use the allocator of the
/// app (`ui.app.gpa`) for its calls.
pub fn picture(ui: *Ui, name: []const u8) Error!*draw_api.Picture {
    if (ui.app.picture(name)) |p| return p;
    return ui.app.createPicture(name) catch |e| switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => error.Refused,
    };
}

/// Paints each canvas again after a change of a picture.
pub fn pictureChanged(ui: *Ui) void {
    ui.app.picturesChanged();
}

/// Removes the picture with the name; false when there is none.
pub fn deletePicture(ui: *Ui, name: []const u8) bool {
    return ui.app.deletePicture(name);
}

/// Gives a text to the screen readers, with the focus where it is
/// (`ztk::announce`).
pub fn announce(ui: *Ui, opts: types.Announce) Error!void {
    return ui.runCall(calls.announce, opts);
}

/// Shows a short message at the bottom of the window (`ztk::toast`), and
/// gives the path of its label.
pub fn toast(ui: *Ui, opts: types.Toast) Error![]const u8 {
    return ui.runCall(calls.toast, opts);
}

/// True when the system and the backend have `feature`, such as "tray"
/// (`ztk::has`).
/// Downloads and installs a package of `ztk get` (`ztk::get`), such as
/// `chromium-codecs`, while the event loop runs, and gives its folder.
/// The embedder gives the grant `chromium`.
pub fn getPackage(ui: *Ui, name: []const u8) Error![]const u8 {
    return ui.runCall(calls.get_package, types.Package{ .name = name });
}

pub fn has(ui: *Ui, feature: []const u8) Error!bool {
    return ui.runCall(calls.has, types.Feature{ .feature = feature });
}

/// The system of the program, such as "macos" (`ztk::platform os`).
pub fn platformOs(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.platform_os, .{});
}

/// The form of the device: desktop, phone, or tablet (`ztk::platform form`).
pub fn platformForm(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.platform_form, .{});
}

/// Adds a stylesheet from the text `css` (`ztk::style add`), and gives
/// its id, such as "style1".
pub fn styleAdd(ui: *Ui, css: []const u8) Error![]const u8 {
    return ui.runCall(calls.style_add, types.Css{ .css = css });
}

/// Adds the stylesheet of `file`, in the folder of the main script
/// (`ztk::style load`), and gives its id.
pub fn styleLoad(ui: *Ui, file: []const u8) Error![]const u8 {
    return ui.runCall(calls.style_load, types.FileArg{ .file = file });
}

/// Removes the stylesheet `id` (`ztk::style remove`).
pub fn styleRemove(ui: *Ui, id: []const u8) Error!void {
    return ui.runCall(calls.style_remove, types.Id{ .id = id });
}

/// The problems of the stylesheet `id`, as a Tcl list of {LINE MESSAGE}
/// pairs (`ztk::style diagnostics`).
pub fn styleDiagnostics(ui: *Ui, id: []const u8) Error![]const u8 {
    return ui.runCall(calls.style_diagnostics, types.Id{ .id = id });
}

/// The look of the app: a name of `styleThemes`, such as "ember",
/// "modern", or "classic" (`ztk::style theme`).
pub fn styleGetTheme(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.style_get_theme, .{});
}

/// The old name of `styleGetTheme`, for one release.
pub const styleTheme = styleGetTheme;

/// Sets the look of the app to a name of `styleThemes`.
pub fn styleSetTheme(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.style_set_theme, types.Name{ .name = name });
}

/// The name of each theme, as a Tcl list, Ember first (`ztk::style themes`).
pub fn styleThemes(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.style_themes, .{});
}

/// The color scheme in use: "light" or "dark" (`ztk::style scheme`).
pub fn styleGetScheme(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.style_get_scheme, .{});
}

/// The old name of `styleGetScheme`, for one release.
pub const styleScheme = styleGetScheme;

/// Sets the color scheme: "light", "dark", or "system".
pub fn styleSetScheme(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.style_set_scheme, types.Name{ .name = name });
}

/// The default cursors: "web" or "tk" (`ztk::style cursors`).
pub fn styleGetCursors(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.style_get_cursors, .{});
}

/// The old name of `styleGetCursors`, for one release.
pub const styleCursors = styleGetCursors;

/// Sets the default cursors: "web" or "tk".
pub fn styleSetCursors(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.style_set_cursors, types.Name{ .name = name });
}

/// The settings of the system that the styles follow, as a Tcl dict
/// (`ztk::style system`).
pub fn styleSystem(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.style_system, .{});
}

/// Sets `option` of the ttk style `style` to `value`, such as
/// "TButton", "-foreground", and "red" (`ttk::style configure`).
pub fn ttkStyleSet(ui: *Ui, style: []const u8, option: []const u8, value: []const u8) Error!void {
    return ui.runCall(calls.ttk_style_set, types.TtkConfigure{ .style = style, .option = option, .value = value });
}

/// The old name of `ttkStyleSet`, for one release.
pub const ttkStyleConfigure = ttkStyleSet;

/// The value of `option` of the ttk style `style` (`ttk::style lookup`).
pub fn ttkStyleLookup(ui: *Ui, style: []const u8, option: []const u8) Error![]const u8 {
    return ui.runCall(calls.ttk_style_lookup, types.TtkLookup{ .style = style, .option = option });
}

/// Sets the theme of ttk, such as "default" or "classic" (`ttk::style
/// theme use`).
pub fn ttkStyleThemeUse(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.ttk_style_theme_use, types.Name{ .name = name });
}

/// Runs `command` one time after `ms` milliseconds (`after`), and gives
/// the id of the timer for `afterCancel`.
pub fn after(ui: *Ui, ms: i32, command: types.Callback(types.Press)) Error![]const u8 {
    return ui.runCall(calls.after, types.After{ .ms = ms, .command = command });
}

/// Runs `command` one time when the app has no events to run (`after
/// idle`), and gives the id of the timer.
pub fn afterIdle(ui: *Ui, command: types.Callback(types.Press)) Error![]const u8 {
    return ui.runCall(calls.after_idle, types.AfterIdle{ .command = command });
}

/// Stops the timer `id` of `after` before it runs (`after cancel`).
pub fn afterCancel(ui: *Ui, id: []const u8) Error!void {
    return ui.runCall(calls.after_cancel, types.Id{ .id = id });
}

/// Shows a message and gives the name of the button (`tk_messageBox`).
pub fn messageBox(ui: *Ui, opts: types.MessageBox) Error![]const u8 {
    return ui.runCall(calls.message_box, opts);
}

/// Shows the color chooser and gives the color (`tk_chooseColor`).
pub fn chooseColor(ui: *Ui, opts: types.ChooseColor) Error![]const u8 {
    return ui.runCall(calls.choose_color, opts);
}

/// Shows the chooser to open a file and gives its path (`tk_getOpenFile`).
pub fn getOpenFile(ui: *Ui, opts: types.FileDialog) Error![]const u8 {
    return ui.runCall(calls.get_open_file, opts);
}

/// Shows the chooser to save a file and gives its path (`tk_getSaveFile`).
pub fn getSaveFile(ui: *Ui, opts: types.FileDialog) Error![]const u8 {
    return ui.runCall(calls.get_save_file, opts);
}

/// Shows the folder chooser and gives its path (`tk_chooseDirectory`).
pub fn chooseDirectory(ui: *Ui, opts: types.ChooseDirectory) Error![]const u8 {
    return ui.runCall(calls.choose_directory, opts);
}

/// The time of the animation clock in milliseconds (`ztk::clock get`).
pub fn clockGet(ui: *Ui) Error!i64 {
    return ui.runCall(calls.clock_get, .{});
}

/// Shows the on-screen keyboard (`ztk::keyboard show`).
pub fn keyboardShow(ui: *Ui) Error!void {
    return ui.runCall(calls.keyboard_show, .{});
}

/// Hides the on-screen keyboard (`ztk::keyboard hide`).
pub fn keyboardHide(ui: *Ui) Error!void {
    return ui.runCall(calls.keyboard_hide, .{});
}

/// Sets the language of the on-screen keyboard, such as "de"
/// (`ztk::keyboard language`).
pub fn keyboardLanguage(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.keyboard_language, types.Name{ .name = name });
}

/// Sets the animation clock on the headless backend (`ztk::clock set`).
pub fn clockSet(ui: *Ui, ms: i64) Error!void {
    return ui.runCall(calls.clock_set, types.Ms{ .ms = ms });
}

/// Puts a file in the recent documents of the system (`ztk::recent add`).
pub fn recentAdd(ui: *Ui, file: []const u8) Error!void {
    return ui.runCall(calls.recent_add, types.FileArg{ .file = file });
}

/// Empties the recent documents of the app (`ztk::recent clear`).
pub fn recentClear(ui: *Ui) Error!void {
    return ui.runCall(calls.recent_clear, .{});
}

/// The progress on the button of the app (`ztk::taskbar progress`).
pub fn taskbarGetProgress(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.taskbar_get_progress, .{});
}

/// The old name of `taskbarGetProgress`, for one release.
pub const taskbarProgress = taskbarGetProgress;

/// Shows a progress on the button of the app (`ztk::taskbar progress`).
pub fn taskbarSetProgress(ui: *Ui, p: types.ProgressValue) Error!void {
    return ui.runCall(calls.taskbar_set_progress, p);
}

/// The count of the badge of the app (`ztk::taskbar badge`).
pub fn taskbarGetBadge(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.taskbar_get_badge, .{});
}

/// The old name of `taskbarGetBadge`, for one release.
pub const taskbarBadge = taskbarGetBadge;

/// Shows a count on the button of the app (`ztk::taskbar badge`).
pub fn taskbarSetBadge(ui: *Ui, count: i64) Error!void {
    return ui.runCall(calls.taskbar_set_badge, types.Count{ .count = count });
}

/// Asks the user to look at the app (`ztk::taskbar attention`).
pub fn taskbarAttention(ui: *Ui) Error!void {
    return ui.runCall(calls.taskbar_attention, .{});
}

/// Makes a document and gives its name (`ztk::document create`).
pub fn documentCreate(ui: *Ui, o: types.DocumentOptions) Error![]const u8 {
    return ui.runCall(calls.document_create, o);
}

/// Changes the options of a document (`DOCUMENT configure`).
pub fn documentSet(ui: *Ui, o: types.DocumentOptions) Error!void {
    return ui.runCall(calls.document_set, o);
}

/// Sets the command that reads the file of a document; it gets the path.
pub fn documentSetReadCommand(ui: *Ui, name: []const u8, command: types.Callback(types.Path)) Error!void {
    return ui.runCall(calls.document_set_read_command, types.DocumentFile{ .name = name, .command = command });
}

/// Sets the command that writes the file of a document; it gets the path.
pub fn documentSetWriteCommand(ui: *Ui, name: []const u8, command: types.Callback(types.Path)) Error!void {
    return ui.runCall(calls.document_set_write_command, types.DocumentFile{ .name = name, .command = command });
}

/// Sets the command that empties the data of the app for a new document.
pub fn documentSetNewCommand(ui: *Ui, name: []const u8, command: types.Callback(types.Press)) Error!void {
    return ui.runCall(calls.document_set_new_command, types.DocumentCommand{ .name = name, .command = command });
}

/// Sets the command that runs after a change of the modified flag or the path.
pub fn documentSetChangedCommand(ui: *Ui, name: []const u8, command: types.Callback(types.Press)) Error!void {
    return ui.runCall(calls.document_set_changed_command, types.DocumentCommand{ .name = name, .command = command });
}

/// Starts an untitled document; false on a cancel (`DOCUMENT new`).
pub fn documentNew(ui: *Ui, name: []const u8) Error!bool {
    return ui.runCall(calls.document_new, types.Name{ .name = name });
}

/// Opens a file, or asks for one when `path` is empty; false on a cancel (`DOCUMENT open`).
pub fn documentOpen(ui: *Ui, name: []const u8, file: []const u8) Error!bool {
    return ui.runCall(calls.document_open, types.DocumentOpen{ .name = name, .file = file });
}

/// Sets the document types of the app, a list of dicts (`ztk::documents configure -types`).
pub fn documentsSetTypes(ui: *Ui, list: []const u8) Error!void {
    return ui.runCall(calls.documents_set_types, types.DocumentsTypes{ .types = list });
}

/// Sets the command that makes a document for a path (`ztk::documents configure -opencommand`).
pub fn documentsSetOpenCommand(ui: *Ui, command: types.Callback(types.Data)) Error!void {
    return ui.runCall(calls.documents_set_open_command, types.DocumentsCommand{ .command = command });
}

/// Sets the command that makes a new document of a type (`ztk::documents configure -newcommand`).
pub fn documentsSetNewCommand(ui: *Ui, command: types.Callback(types.Data)) Error!void {
    return ui.runCall(calls.documents_set_new_command, types.DocumentsCommand{ .command = command });
}

/// Opens a file in a document and gives its name; an empty path asks (`ztk::documents open`).
pub fn documentsOpen(ui: *Ui, file: []const u8) Error![]const u8 {
    return ui.runCall(calls.documents_open, types.FileArg{ .file = file });
}

/// Makes a new document of a type, or of the first editor type (`ztk::documents new`).
pub fn documentsNew(ui: *Ui, doc_type: []const u8) Error![]const u8 {
    return ui.runCall(calls.documents_new, types.DocumentsNew{ .doc_type = doc_type });
}

/// The names of the documents (`ztk::documents list`).
pub fn documentsList(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.documents_list, .{});
}

/// The document of the focus, or the last one (`ztk::documents current`).
pub fn documentsCurrent(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.documents_current, .{});
}

/// The document that has a path, or an empty name (`ztk::documents find`).
pub fn documentsFind(ui: *Ui, file: []const u8) Error![]const u8 {
    return ui.runCall(calls.documents_find, types.FileArg{ .file = file });
}

/// Asks to save each modified document; false at the first cancel (`ztk::documents closeall`).
pub fn documentsCloseAll(ui: *Ui) Error!bool {
    return ui.runCall(calls.documents_close_all, .{});
}

/// The recent documents of the app, the newest first (`ztk::documents recent`).
pub fn documentsRecent(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.documents_recent, .{});
}

pub fn documentsRecover(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.documents_recover, .{});
}

pub fn documentsRecoverFile(ui: *Ui, file: []const u8) Error![]const u8 {
    return ui.runCall(calls.documents_recover_file, types.FileArg{ .file = file });
}

/// Puts a file first in the recent documents (`ztk::documents recent add`).
pub fn documentsRecentAdd(ui: *Ui, file: []const u8) Error!void {
    return ui.runCall(calls.documents_recent_add, types.FileArg{ .file = file });
}

/// Takes a file out of the recent documents (`ztk::documents recent remove`).
pub fn documentsRecentRemove(ui: *Ui, file: []const u8) Error!void {
    return ui.runCall(calls.documents_recent_remove, types.FileArg{ .file = file });
}

/// Empties the recent documents (`ztk::documents recent clear`).
pub fn documentsRecentClear(ui: *Ui) Error!void {
    return ui.runCall(calls.documents_recent_clear, .{});
}

/// Fills a menu with the recent documents, at each change (`ztk::documents recent menu`).
pub fn documentsRecentMenu(ui: *Ui, menu: Widget) Error!void {
    return ui.runCall(calls.documents_recent_menu, types.MenuArg{ .menu = menu });
}

/// Writes a document to its path, or asks for one; false on a cancel (`DOCUMENT save`).
pub fn documentSave(ui: *Ui, name: []const u8) Error!bool {
    return ui.runCall(calls.document_save, types.Name{ .name = name });
}

/// Writes a copy of a document in a type, with no change of its path,
/// type, or modified state; an empty type or path asks. False on a
/// cancel (`DOCUMENT export ?TYPE? ?PATH?`).
pub fn documentExport(ui: *Ui, name: []const u8, type_: []const u8, file: []const u8) Error!bool {
    return ui.runCall(calls.document_export, types.DocumentExport{ .name = name, .type_ = type_, .file = file });
}

/// Reads the file of a document again, after a question when it is
/// modified. False on a cancel.
pub fn documentRevert(ui: *Ui, name: []const u8) Error!bool {
    return ui.runCall(calls.document_revert, types.Name{ .name = name });
}

/// Asks for a path and writes a document to it; false on a cancel (`DOCUMENT saveas`).
pub fn documentSaveAs(ui: *Ui, name: []const u8) Error!bool {
    return ui.runCall(calls.document_save_as, types.Name{ .name = name });
}

/// Asks to save a modified document; true when it can go (`DOCUMENT close`).
pub fn documentClose(ui: *Ui, name: []const u8) Error!bool {
    return ui.runCall(calls.document_close, types.Name{ .name = name });
}

/// True when a document has changes that are not saved (`DOCUMENT modified`).
pub fn documentGetModified(ui: *Ui, name: []const u8) Error!bool {
    return ui.runCall(calls.document_get_modified, types.Name{ .name = name });
}

/// Sets the modified flag of a document (`DOCUMENT modified`).
pub fn documentSetModified(ui: *Ui, name: []const u8, modified: bool) Error!void {
    return ui.runCall(calls.document_set_modified, types.DocumentModified{ .name = name, .modified = modified });
}

/// Counts a change of a document and gives the modified state (`DOCUMENT change`).
pub fn documentChange(ui: *Ui, name: []const u8, change: types.DocumentChangeKind) Error!bool {
    return ui.runCall(calls.document_change, types.DocumentChange{ .name = name, .change = change });
}

/// The path of a document, empty for an untitled one (`DOCUMENT path`).
pub fn documentPath(ui: *Ui, name: []const u8) Error![]const u8 {
    return ui.runCall(calls.document_path, types.Name{ .name = name });
}

/// Removes a document and its command (`DOCUMENT destroy`).
pub fn documentDelete(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.document_delete, types.Name{ .name = name });
}

/// Registers a global shortcut and gives its name (`ztk::hotkey add`).
pub fn hotkeyAdd(ui: *Ui, sequence: []const u8, command: types.Callback(types.Press)) Error![]const u8 {
    return ui.runCall(calls.hotkey_add, types.Hotkey{ .sequence = sequence, .command = command });
}

/// Removes a global shortcut (`ztk::hotkey remove`).
pub fn hotkeyRemove(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.hotkey_remove, types.Name{ .name = name });
}

/// The names of the global shortcuts, as a Tcl list (`ztk::hotkey names`).
pub fn hotkeyNames(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.hotkey_names, .{});
}

/// The options of the light that follows the focus (`ztk::lamplight`).
pub fn lamplightGet(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.lamplight_get, .{});
}

/// Sets the light that follows the focus (`ztk::lamplight`).
pub fn lamplightSet(ui: *Ui, o: types.Lamplight) Error!void {
    return ui.runCall(calls.lamplight_set, o);
}

/// Puts an action in the table of shortcuts, with its keys as a Tcl
/// list, such as "Primary+Z" (`ztk::shortcut add`).
pub fn shortcutAdd(ui: *Ui, s: types.Shortcut) Error!void {
    return ui.runCall(calls.shortcut_add, s);
}

/// Sets the command of an action of the table of shortcuts
/// (`ztk::shortcut command`).
pub fn shortcutCommand(ui: *Ui, action: []const u8, command: types.Callback(types.Press)) Error!void {
    return ui.runCall(calls.shortcut_command, types.ShortcutCommand{ .action = action, .command = command });
}

/// Removes an action from the table of shortcuts (`ztk::shortcut remove`).
pub fn shortcutRemove(ui: *Ui, action: []const u8) Error!void {
    return ui.runCall(calls.shortcut_remove, types.ShortcutAction{ .action = action });
}

/// The accelerator text of an action for a menu entry, such as "Ctrl+Z"
/// (`ztk::shortcut accelerator`).
pub fn shortcutAccelerator(ui: *Ui, action: []const u8) Error![]const u8 {
    return ui.runCall(calls.shortcut_accelerator, types.ShortcutAction{ .action = action });
}

/// The tooltip text of an action, such as "Undo (Ctrl+Z)" (`ztk::shortcut tip`).
pub fn shortcutTip(ui: *Ui, action: []const u8) Error![]const u8 {
    return ui.runCall(calls.shortcut_tip, types.ShortcutAction{ .action = action });
}

/// The bind sequences of an action, as a Tcl list (`ztk::shortcut sequence`).
pub fn shortcutSequence(ui: *Ui, action: []const u8) Error![]const u8 {
    return ui.runCall(calls.shortcut_sequence, types.ShortcutAction{ .action = action });
}

/// The table of shortcuts, as a Tcl list (`ztk::shortcut list`).
pub fn shortcutList(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.shortcut_list, .{});
}

/// Runs the command of an action (`ztk::shortcut invoke`).
pub fn shortcutInvoke(ui: *Ui, action: []const u8) Error![]const u8 {
    return ui.runCall(calls.shortcut_invoke, types.ShortcutAction{ .action = action });
}

/// Runs a Tcl script with at most `limit` compute units, and gives its
/// result (`ztk::limit -compute`).
pub fn limitCompute(ui: *Ui, limit: i64, script: []const u8) Error![]const u8 {
    return ui.runCall(calls.limit_compute, types.Limited{ .limit = limit, .script = script });
}

/// Runs a Tcl script that can allocate at most `limit` bytes, and gives
/// its result (`ztk::limit -memory`).
pub fn limitMemory(ui: *Ui, limit: i64, script: []const u8) Error![]const u8 {
    return ui.runCall(calls.limit_memory, types.Limited{ .limit = limit, .script = script });
}

/// Copies a rectangle of a photo into another (`ztk::photo crop`).
pub fn photoCrop(ui: *Ui, a: types.CropArgs) Error!void {
    return ui.runCall(calls.photo_crop, a);
}

/// Flips a photo into another (`ztk::photo flip`).
pub fn photoFlip(ui: *Ui, a: types.FlipArgs) Error!void {
    return ui.runCall(calls.photo_flip, a);
}

/// Turns a photo upright from its EXIF orientation (`ztk::photo orient`).
pub fn photoOrient(ui: *Ui, a: types.OrientArgs) Error!void {
    return ui.runCall(calls.photo_orient, a);
}

/// The EXIF orientation of a JPEG as base64 (`ztk::photo orientation`).
pub fn photoOrientation(ui: *Ui, data: []const u8) Error!i64 {
    return ui.runCall(calls.photo_orientation, types.ImageData{ .data = data });
}

/// Scales a photo into another (`ztk::photo resize`).
pub fn photoResize(ui: *Ui, a: types.ResizeArgs) Error!void {
    return ui.runCall(calls.photo_resize, a);
}

/// Turns a photo into another (`ztk::photo rotate`).
pub fn photoRotate(ui: *Ui, a: types.RotateArgs) Error!void {
    return ui.runCall(calls.photo_rotate, a);
}

/// Stops an animation (`ztk::animate cancel`).
pub fn animateCancel(ui: *Ui, id: []const u8) Error!void {
    return ui.runCall(calls.animate_cancel, types.Id{ .id = id });
}

/// Pauses an animation (`ztk::animate pause`).
pub fn animatePause(ui: *Ui, id: []const u8) Error!void {
    return ui.runCall(calls.animate_pause, types.Id{ .id = id });
}

/// Runs a paused animation again (`ztk::animate resume`).
pub fn animateResume(ui: *Ui, id: []const u8) Error!void {
    return ui.runCall(calls.animate_resume, types.Id{ .id = id });
}

/// The ids of the running animations (`ztk::animate info`).
pub fn animateInfo(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.animate_info, .{});
}

/// True when the system asks for less motion (`ztk::animate reduce`).
pub fn animateReduce(ui: *Ui) Error!bool {
    return ui.runCall(calls.animate_reduce, .{});
}

/// Makes a tray icon and gives its name (`ztk::tray create`).
pub fn trayCreate(ui: *Ui, a: types.TrayArgs) Error![]const u8 {
    return ui.runCall(calls.tray_create, a);
}

/// Changes a tray icon (`ztk::tray configure`).
pub fn traySet(ui: *Ui, o: types.TrayOptions) Error!void {
    return ui.runCall(calls.tray_set, o);
}

/// The old name of `traySet`, for one release.
pub const trayConfigure = traySet;

/// Removes a tray icon (`ztk::tray destroy`).
pub fn trayDelete(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.tray_delete, types.Name{ .name = name });
}

/// The old name of `trayDelete`, for one release.
pub const trayDestroy = trayDelete;

/// The names of the tray icons (`ztk::tray names`).
pub fn trayNames(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.tray_names, .{});
}

/// The bytes of a dropped file as base64 (`ztk::dnd read`).
pub fn dndRead(ui: *Ui, file: []const u8) Error![]const u8 {
    return ui.runCall(calls.dnd_read, types.FileArg{ .file = file });
}

/// Starts or stops the record of the call that sets each option, for
/// `debugWhy` (`ztk::debug sources`).
pub fn debugSetSources(ui: *Ui, on: bool) Error!void {
    return ui.runCall(calls.debug_set_sources, types.Flag{ .flag = on });
}

/// Deprecated: `debugSetSources(true)`, for one release.
pub fn debugSourcesOn(ui: *Ui) Error!void {
    return ui.debugSetSources(true);
}

/// Deprecated: `debugSetSources(false)`, for one release.
pub fn debugSourcesOff(ui: *Ui) Error!void {
    return ui.debugSetSources(false);
}

/// Starts a ring of records (`ztk::debug trace start`).
pub fn debugTraceStart(ui: *Ui, o: types.TraceStart) Error!void {
    return ui.runCall(calls.debug_trace_start, o);
}

/// Stops the trace (`ztk::debug trace stop`).
pub fn debugTraceStop(ui: *Ui) Error!void {
    return ui.runCall(calls.debug_trace_stop, .{});
}

/// Removes the records of the trace (`ztk::debug trace clear`).
pub fn debugTraceClear(ui: *Ui) Error!void {
    return ui.runCall(calls.debug_trace_clear, .{});
}

/// The state of the trace, as a dict (`ztk::debug trace status`).
pub fn debugTraceStatus(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.debug_trace_status, .{});
}

/// The records of the trace, as a list of dicts (`ztk::debug trace records`).
pub fn debugTraceRecords(ui: *Ui, o: types.TraceFilter) Error![]const u8 {
    return ui.runCall(calls.debug_trace_records, o);
}

/// What ran for the last event of the trace (`ztk::debug ran`).
pub fn debugRan(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.debug_ran, .{});
}

/// Keeps the main window under a name (`ztk::debug mark`).
pub fn debugMark(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.debug_mark, types.Name{ .name = name });
}

/// The changes since a mark, as a dict (`ztk::debug diff`).
pub fn debugDiff(ui: *Ui, a: types.DiffArgs) Error![]const u8 {
    return ui.runCall(calls.debug_diff, a);
}

/// The changes since a mark, as lines (`ztk::debug changes`).
pub fn debugChanges(ui: *Ui, name: []const u8) Error![]const u8 {
    return ui.runCall(calls.debug_changes, types.Name{ .name = name });
}

/// Removes a mark (`ztk::debug forget`).
pub fn debugForget(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.debug_forget, types.Name{ .name = name });
}

/// The names of the marks (`ztk::debug marks`).
pub fn debugMarks(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.debug_marks, .{});
}

/// A viewer of the pages of a PDF document of `ztcl::pdf`, a new child
/// of `parent` (`ztk::pdfview`). It builds a page only when the page
/// comes into view. The `path` of `opts` is not used.
pub fn pdfview(ui: *Ui, parent: Widget, opts: types.PdfView) Error!Widget {
    const base = if (std.mem.eql(u8, parent.path, ".")) "" else parent.path;
    ui.next_name += 1;
    var o = opts;
    o.path = try std.fmt.allocPrint(ui.arena.allocator(), "{s}.w{d}", .{ base, ui.next_name });
    try ui.runCall(calls.pdfview, o);
    return .{ .ui = ui, .path = o.path };
}

/// Names an action of the game (`ztk::game action`).
pub fn gameAction(ui: *Ui, a: types.ActionSources) Error!void {
    return ui.runCall(calls.game_action, a);
}

/// Names an axis of the game (`ztk::game axis`).
pub fn gameAxis(ui: *Ui, a: types.AxisSources) Error!void {
    return ui.runCall(calls.game_axis, a);
}

/// The value of an axis, from -1 to 1 (`ztk::game axis`).
pub fn gameGetAxis(ui: *Ui, name: []const u8) Error!f64 {
    return ui.runCall(calls.game_get_axis, types.Name{ .name = name });
}

/// The old name of `gameGetAxis`, for one release.
pub const gameAxisValue = gameGetAxis;

/// True when the action was pressed in this step (`ztk::game pressed`).
pub fn gamePressed(ui: *Ui, name: []const u8) Error!bool {
    return ui.runCall(calls.game_pressed, types.Name{ .name = name });
}

/// True while the action is held (`ztk::game held`).
pub fn gameHeld(ui: *Ui, name: []const u8) Error!bool {
    return ui.runCall(calls.game_held, types.Name{ .name = name });
}

/// True when the action was released in this step (`ztk::game released`).
pub fn gameReleased(ui: *Ui, name: []const u8) Error!bool {
    return ui.runCall(calls.game_released, types.Name{ .name = name });
}

/// Starts the loop of the game (`ztk::game loop`).
pub fn gameLoop(ui: *Ui, o: types.LoopOptions) Error!void {
    return ui.runCall(calls.game_loop, o);
}

/// Sets the function that draws each frame (`ztk::game loop -draw`).
pub fn gameDraw(ui: *Ui, draw: types.Callback(types.Press)) Error!void {
    return ui.runCall(calls.game_draw, types.GameDraw{ .draw = draw });
}

/// Sets the speed of the game: the seconds of the game in each second of
/// the clock, from 0 to 16 (`ztk::game loop -scale`).
pub fn gameSetScale(ui: *Ui, scale: f64) Error!void {
    return ui.runCall(calls.game_set_scale, types.GameScale{ .scale = scale });
}

/// Stops the loop (`ztk::game stop`).
pub fn gameStop(ui: *Ui) Error!void {
    return ui.runCall(calls.game_stop, .{});
}

/// Pauses the loop (`ztk::game pause`).
pub fn gamePause(ui: *Ui) Error!void {
    return ui.runCall(calls.game_pause, .{});
}

/// Runs the paused loop again (`ztk::game resume`).
pub fn gameResume(ui: *Ui) Error!void {
    return ui.runCall(calls.game_resume, .{});
}

/// Runs a count of steps now (`ztk::game step`).
pub fn gameStep(ui: *Ui, count: i64) Error!void {
    return ui.runCall(calls.game_step, types.Count{ .count = count });
}

/// The count of steps since the start (`ztk::game time`).
pub fn gameTime(ui: *Ui) Error!i64 {
    return ui.runCall(calls.game_time, .{});
}

/// The state of the loop, as a dict (`ztk::game info`).
pub fn gameInfo(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.game_info, .{});
}

/// The mouse and the fingers, as a list of dicts (`ztk::game pointers`).
pub fn gamePointers(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.game_pointers, .{});
}

/// A number from 0 to 1 (`ztk::game random`).
pub fn gameRandom(ui: *Ui) Error!f64 {
    return ui.runCall(calls.game_random, .{});
}

/// An integer from min to max (`ztk::game random`).
pub fn gameRandomInt(ui: *Ui, min: i64, max: i64) Error!i64 {
    return ui.runCall(calls.game_random_int, types.RandomRange{ .min = min, .max = max });
}

/// Starts the generator again from a seed (`ztk::game random -seed`).
pub fn gameSetSeed(ui: *Ui, seed: i64) Error!void {
    return ui.runCall(calls.game_set_seed, types.Seed{ .seed = seed });
}

/// The old name of `gameSetSeed`, for one release.
pub const gameSeed = gameSetSeed;

/// Writes a dict as a save (`ztk::game save`).
pub fn gameSave(ui: *Ui, name: []const u8, dict: []const u8) Error!void {
    return ui.runCall(calls.game_save, types.GameSave{ .name = name, .dict = dict });
}

/// The dict defaults with the keys of a save over it (`ztk::game load`).
pub fn gameLoad(ui: *Ui, name: []const u8, defaults: []const u8) Error![]const u8 {
    return ui.runCall(calls.game_load, types.GameLoad{ .name = name, .defaults = defaults });
}

/// Makes a scene and gives its path (`ztk::scene create`).
pub fn sceneCreate(ui: *Ui, a: types.SceneOptions) Error![]const u8 {
    return ui.runCall(calls.scene_create, a);
}

/// Ends an animation of a scene (`ztk::scene stop`).
pub fn sceneStop(ui: *Ui, id: []const u8) Error!void {
    return ui.runCall(calls.scene_stop, types.Id{ .id = id });
}

/// Makes a named font and gives its name (`font create`).
pub fn fontCreate(ui: *Ui, spec: types.FontSpec) Error![]const u8 {
    return ui.runCall(calls.font_create, spec);
}

/// Changes the look of a named font (`font configure`).
pub fn fontSet(ui: *Ui, spec: types.FontSpec) Error!void {
    return ui.runCall(calls.font_set, spec);
}

/// The old name of `fontSet`, for one release.
pub const fontConfigure = fontSet;

/// Deletes a named font (`font delete`).
pub fn fontDelete(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.font_delete, types.Name{ .name = name });
}

/// The width in pixels of `text` in `font` (`font measure`).
/// Makes an empty picture of `ztk::draw` with the name, and gives the
/// name. `picture` gives the picture itself.
pub fn drawCreate(ui: *Ui, name: []const u8) Error![]const u8 {
    return ui.runCall(calls.draw_create, types.Name{ .name = name });
}

/// Adds the fill of a path, in the path data of SVG, to a picture
/// (`ztk::draw fill`).
pub fn drawFill(ui: *Ui, opts: types.DrawFill) Error!void {
    return ui.runCall(calls.draw_fill, opts);
}

/// Adds the stroke of a path, in the path data of SVG, to a picture
/// (`ztk::draw stroke`).
pub fn drawStroke(ui: *Ui, opts: types.DrawStroke) Error!void {
    return ui.runCall(calls.draw_stroke, opts);
}

/// Adds a rect with radii, smooth corners, and a border to a picture
/// (`ztk::draw rect`).
pub fn drawRect(ui: *Ui, opts: types.DrawRect) Error!void {
    return ui.runCall(calls.draw_rect, opts);
}

/// Adds a line of text in a font of Tk to a picture, with the left end
/// of its base line at the point (`ztk::draw text`).
pub fn drawText(ui: *Ui, opts: types.DrawText) Error!void {
    return ui.runCall(calls.draw_text, opts);
}

/// Adds a photo stretched to a rect to a picture (`ztk::draw image`).
pub fn drawImage(ui: *Ui, opts: types.DrawImage) Error!void {
    return ui.runCall(calls.draw_image, opts);
}

/// Starts a transform, a clip, and an opacity for the next commands of
/// a picture, until the pop (`ztk::draw push`).
pub fn drawPush(ui: *Ui, opts: types.DrawPush) Error!void {
    return ui.runCall(calls.draw_push, opts);
}

/// Ends the last push of a picture (`ztk::draw pop`).
pub fn drawPop(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.draw_pop, types.Name{ .name = name });
}

/// Draws another picture by its name inside a picture, with a transform
/// (`ztk::draw picture`).
pub fn drawPicture(ui: *Ui, opts: types.DrawPicture) Error!void {
    return ui.runCall(calls.draw_picture, opts);
}

/// Removes each command of a picture (`ztk::draw clear`).
pub fn drawClear(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.draw_clear, types.Name{ .name = name });
}

/// Removes a picture (`ztk::draw delete`).
pub fn drawDelete(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.draw_delete, types.Name{ .name = name });
}

/// The names of the pictures, as a Tcl list (`ztk::draw names`).
pub fn drawNames(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.draw_names, .{});
}

/// Draws a picture with the CPU renderer into a photo (`ztk::draw render`).
pub fn drawRender(ui: *Ui, opts: types.DrawRender) Error!void {
    return ui.runCall(calls.draw_render, opts);
}

/// The bytes of a PDF file of one page with a picture (`ztk::draw pdf`).
pub fn drawPdf(ui: *Ui, page: types.DrawPage) Error![]const u8 {
    return ui.runCall(calls.draw_pdf, page);
}

/// An SVG document with a picture (`ztk::draw svg`).
pub fn drawSvg(ui: *Ui, page: types.DrawPage) Error![]const u8 {
    return ui.runCall(calls.draw_svg, page);
}

pub fn fontMeasure(ui: *Ui, font: []const u8, text: []const u8) Error!i64 {
    return ui.runCall(calls.font_measure, types.FontText{ .font = font, .text = text });
}

/// The font families of the system, as a Tcl list (`font families`).
pub fn fontFamilies(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.font_families, .{});
}

/// The value of an option of a font, such as "-size" (`font actual`).
pub fn fontActual(ui: *Ui, font: []const u8, option: []const u8) Error![]const u8 {
    return ui.runCall(calls.font_actual, types.FontQuery{ .font = font, .option = option });
}

/// A metric of a font in pixels, such as "-linespace" (`font metrics`).
pub fn fontMetrics(ui: *Ui, font: []const u8, option: []const u8) Error!i64 {
    return ui.runCall(calls.font_metrics, types.FontQuery{ .font = font, .option = option });
}

/// Makes a photo image and gives its name (`image create photo`).
pub fn imageCreatePhoto(ui: *Ui, photo: types.Photo) Error![]const u8 {
    return ui.runCall(calls.image_create_photo, photo);
}

/// Deletes an image (`image delete`).
pub fn imageDelete(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.image_delete, types.Name{ .name = name });
}

/// The width of an image in pixels (`image width`).
pub fn imageWidth(ui: *Ui, name: []const u8) Error!i64 {
    return ui.runCall(calls.image_width, types.Name{ .name = name });
}

/// The height of an image in pixels (`image height`).
pub fn imageHeight(ui: *Ui, name: []const u8) Error!i64 {
    return ui.runCall(calls.image_height, types.Name{ .name = name });
}

/// The type of an image, such as photo (`image type`).
pub fn imageType(ui: *Ui, name: []const u8) Error![]const u8 {
    return ui.runCall(calls.image_type, types.Name{ .name = name });
}

/// The names of the images, as a Tcl list (`image names`).
pub fn imageNames(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.image_names, .{});
}

/// Puts image data, a color, or a list of rows of colors into a photo
/// (`IMAGENAME put`).
pub fn imagePut(ui: *Ui, put: types.ImagePut) Error!void {
    return ui.runCall(calls.image_put, put);
}

/// The red, green, and blue of a pixel of a photo, as a Tcl list
/// (`IMAGENAME get`).
pub fn imageGetPixel(ui: *Ui, name: []const u8, x: i64, y: i64) Error![]const u8 {
    return ui.runCall(calls.image_get_pixel, types.ImagePixel{ .name = name, .x = x, .y = y });
}

/// The data of a photo as text: with no format, the rows of colors as a
/// Tcl list. A format of bytes, such as png, needs `imageWrite`
/// (`IMAGENAME data`).
pub fn imageData(ui: *Ui, data: types.ImageDataOptions) Error![]const u8 {
    return ui.runCall(calls.image_data, data);
}

/// Writes a photo to a file (`IMAGENAME write`).
pub fn imageWrite(ui: *Ui, write: types.ImageWrite) Error!void {
    return ui.runCall(calls.image_write, write);
}

/// Reads a file into a photo (`IMAGENAME read`).
pub fn imageRead(ui: *Ui, read: types.ImageRead) Error!void {
    return ui.runCall(calls.image_read, read);
}

/// Makes each pixel of a photo transparent (`IMAGENAME blank`).
pub fn imageBlank(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.image_blank, types.Name{ .name = name });
}

/// Copies a photo into a photo (`IMAGENAME copy`).
pub fn imageCopy(ui: *Ui, copy: types.ImageCopy) Error!void {
    return ui.runCall(calls.image_copy, copy);
}

/// Changes the options of a photo (`IMAGENAME configure`).
pub fn imageSet(ui: *Ui, photo: types.Photo) Error!void {
    return ui.runCall(calls.image_set, photo);
}

/// The value of an option of an image, such as "-width" (`IMAGENAME cget`).
pub fn imageGetOption(ui: *Ui, name: []const u8, option: []const u8) Error![]const u8 {
    return ui.runCall(calls.image_get_option, types.ImageOption{ .name = name, .option = option });
}

/// Adds an entry to the option database (`option add`).
pub fn optionAdd(ui: *Ui, pattern: []const u8, value: []const u8) Error!void {
    return ui.runCall(calls.option_add, types.OptionAdd{ .pattern = pattern, .value = value });
}

/// Empties the option database (`option clear`).
pub fn optionClear(ui: *Ui) Error!void {
    return ui.runCall(calls.option_clear, .{});
}

/// The name of the app (`tk appname`).
pub fn tkGetAppname(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.tk_get_appname, .{});
}

/// The old name of `tkGetAppname`, for one release.
pub const tkAppname = tkGetAppname;

/// Sets the name of the app, and gives the unique name (`tk appname`).
pub fn tkSetAppname(ui: *Ui, name: []const u8) Error![]const u8 {
    return ui.runCall(calls.tk_set_appname, types.Name{ .name = name });
}

/// The pixels of a point, as a decimal number (`tk scaling`).
pub fn tkGetScaling(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.tk_get_scaling, .{});
}

/// The old name of `tkGetScaling`, for one release.
pub const tkScaling = tkGetScaling;

/// Sets the pixels of a point (`tk scaling`).
pub fn tkSetScaling(ui: *Ui, factor: f64) Error!void {
    return ui.runCall(calls.tk_set_scaling, types.Scaling{ .factor = factor });
}

/// The window system: aqua, win32, or x11 (`tk windowingsystem`).
pub fn tkWindowingsystem(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.tk_windowingsystem, .{});
}

/// Runs the events until a global variable is set (`tkwait variable`).
pub fn tkwaitVariable(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.tkwait_variable, types.Name{ .name = name });
}

/// Makes a variable with the value `initial`, for the `textvariable` or
/// the `variable` of a widget (`Var.zig`).
pub fn variable(ui: *Ui, comptime T: type, initial: T) Error!Var(T) {
    ui.next_var += 1;
    if (ui.next_var == 1) _ = try ui.call(&.{ .{ .str = "namespace" }, .{ .str = "eval" }, .{ .str = "::ztk::api" }, .{ .str = "" } });
    const v: Var(T) = .{ .ui = ui, .name = try std.fmt.allocPrint(ui.arena.allocator(), "::ztk::api::v{d}", .{ui.next_var}) };
    try v.set(initial);
    return v;
}

/// Makes a widget of the Tk class command `class` under `parent`, with
/// a new name, and sets `opts`.
pub fn create(ui: *Ui, comptime class: []const u8, parent: Widget, opts: anytype) Error!Widget {
    const base = if (std.mem.eql(u8, parent.path, ".")) "" else parent.path;
    ui.next_name += 1;
    const path = try std.fmt.allocPrint(ui.arena.allocator(), "{s}.w{d}", .{ base, ui.next_name });
    const w: Widget = .{ .ui = ui, .path = path };
    const cls = ui.app.classes.get(class) orelse return error.Refused;
    var buf: [256]Value = undefined;
    const ps = try w.pairs(opts, &buf);
    ui.app.enter();
    defer ui.app.leave();
    _ = @import("../widget.zig").make(ui.app, cls, path, ps) catch |e| return Widget.refused(e);
    try w.applyA11y(opts);
    return w;
}

/// The value of a callback, which calls `cb` with `w` and the words of
/// Tk (event.zig): a command value of ztcl (ztcl#2395) with the text
/// ::ztk::api::cbN, and no command in
/// a namespace (ztk#2247). A callback of an event with fields is the
/// list of the value and its field words (" %x %y"), which the run site
/// replaces with the values of the event. The hold lives as long as the
/// Ui.
pub fn holdValue(ui: *Ui, w: Widget, comptime E: type, cb: types.Callback(E)) Error!Value {
    return ui.holdAs(w, E, cb, false);
}

/// `holdValue` of a callback that runs one time, the command of `after`:
/// the hold is freed after the call.
pub fn holdValueOnce(ui: *Ui, w: Widget, cb: types.Callback(types.Press)) Error!Value {
    return ui.holdAs(w, types.Press, cb, true);
}

fn holdAs(ui: *Ui, w: Widget, comptime E: type, cb: types.Callback(E), once: bool) Error!Value {
    const On = struct {
        cb: types.Callback(E),
        widget: Widget,
        once: bool = false,

        fn free(gpa: std.mem.Allocator, p: *anyopaque) void {
            gpa.destroy(@as(*@This(), @ptrCast(@alignCast(p))));
        }

        fn call(it: *ztcl.Interp, argv: []const Value, site: ?*ztcl.interp.Cmd) ztcl.Error!Value {
            const c: ?*ztcl.interp.Command = it.findCommand(try it.str(argv[0])) orelse if (site) |s| s.resolved else null;
            const h: *Hold = @ptrCast(@alignCast((c orelse return Value.empty).ctx orelse return Value.empty));
            const on: *@This() = @ptrCast(@alignCast(h.data));
            var words: [event.max_words][]const u8 = undefined;
            const n = @min(argv.len - 1, words.len);
            for (argv[1..][0..n], 0..) |a, i| words[i] = try it.str(a);
            var ev = event.parse(E, words[0..n]) orelse return Value.empty;
            ev.widget = on.widget;
            const r = on.cb.f(on.cb.ctx, ev);
            if (on.once) {
                const u = h.ui;
                for (u.holds.items, 0..) |x, i| if (x == h) {
                    _ = u.holds.swapRemove(i);
                    break;
                };
                h.free(u.gpa, h.data);
                u.gpa.destroy(h);
                c.?.ctx = null;
            }
            return if (@TypeOf(r) == bool) .{ .int = @intFromBool(r) } else Value.empty;
        }
    };
    const on = try ui.gpa.create(On);
    errdefer ui.gpa.destroy(on);
    on.* = .{ .cb = cb, .widget = w, .once = once };
    const h = try ui.gpa.create(Hold);
    errdefer ui.gpa.destroy(h);
    ui.cb_count += 1;
    var buf: [40]u8 = undefined;
    const name = std.fmt.bufPrint(&buf, "::ztk::api::cb{d}", .{ui.cb_count}) catch unreachable;
    h.* = .{ .data = on, .free = On.free, .ui = ui };
    try ui.holds.append(ui.gpa, h);
    errdefer _ = ui.holds.pop();
    const cv = ui.it.commandValue(name, On.call, h) catch return error.OutOfMemory;
    h.cmd = ui.it.commandOfValue(cv);
    return event.withFields(&ui.it, cv, event.suffix(E));
}

/// A callback that runs one time, the command of `after`: the hold is
/// freed after the call (`holdValueOnce`).
pub fn holdOnce(ui: *Ui, w: Widget, cb: types.Callback(types.Press)) Error!Value {
    return ui.holdValueOnce(w, cb);
}

/// The values of the options of a style for each state, as a list (ttk::style map).
pub fn ttkStyleGetMap(ui: *Ui, style: []const u8) Error![]const u8 {
    return ui.runCall(calls.ttk_style_get_map, types.Style{ .style = style });
}

/// The old name of `ttkStyleGetMap`, for one release.
pub const ttkStyleMap = ttkStyleGetMap;

/// Sets the values of an option of a style for each state, such as
/// TButton, -background, and {active #1d4ed8} (ttk::style map).
pub fn ttkStyleSetMap(ui: *Ui, style: []const u8, option: []const u8, value: []const u8) Error!void {
    return ui.runCall(calls.ttk_style_set_map, types.TtkConfigure{ .style = style, .option = option, .value = value });
}

/// The layout of a style: its elements and their places, as a list (ttk::style layout).
pub fn ttkStyleLayout(ui: *Ui, style: []const u8) Error![]const u8 {
    return ui.runCall(calls.ttk_style_layout, types.Style{ .style = style });
}

/// The names of the elements of the current theme (ttk::style element names).
pub fn ttkStyleElementNames(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.ttk_style_element_names, .{});
}

/// The id of the atom of a name (winfo atom).
pub fn winfoAtom(ui: *Ui, value: []const u8) Error!i64 {
    return ui.runCall(calls.winfo_atom, types.Word{ .value = value });
}

/// The name of the atom of an id (winfo atomname).
pub fn winfoAtomname(ui: *Ui, value: []const u8) Error![]const u8 {
    return ui.runCall(calls.winfo_atomname, types.Word{ .value = value });
}

/// The widget at a point of the screen, or an empty text (winfo containing).
pub fn winfoContaining(ui: *Ui, rootx: i32, rooty: i32) Error![]const u8 {
    return ui.runCall(calls.winfo_containing, types.RootXy{ .rootx = rootx, .rooty = rooty });
}

/// The names of the apps of the display, as a list (winfo interps).
pub fn winfoInterps(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.winfo_interps, .{});
}

/// The path of the widget with a window id (winfo pathname).
pub fn winfoPathname(ui: *Ui, value: []const u8) Error![]const u8 {
    return ui.runCall(calls.winfo_pathname, types.Word{ .value = value });
}

/// The folder of the data of the app (tk appdata).
pub fn tkAppdata(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.tk_appdata, .{});
}

/// True when the screen is a touch screen (tk touchscreen).
pub fn tkTouchscreen(ui: *Ui) Error!bool {
    return ui.runCall(calls.tk_touchscreen, .{});
}

/// The milliseconds since the last input of the user (tk inactive).
pub fn tkInactive(ui: *Ui) Error!i64 {
    return ui.runCall(calls.tk_inactive, .{});
}

/// True when the app uses the input methods of the system (tk useinputmethods).
pub fn tkUseinputmethods(ui: *Ui) Error!bool {
    return ui.runCall(calls.tk_useinputmethods, .{});
}

/// The kinds of the images, such as photo, as a list (image types).
pub fn imageTypes(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.image_types, .{});
}

/// True when a widget shows the image (image inuse).
pub fn imageInuse(ui: *Ui, image: []const u8) Error!bool {
    return ui.runCall(calls.image_inuse, types.ImageName{ .image = image });
}

/// Loads the fonts of a file, such as a TTF file (font load).
pub fn fontLoad(ui: *Ui, o: types.FontLoad) Error!void {
    return ui.runCall(calls.font_load, o);
}

/// The names of the named fonts, as a list (font names).
pub fn fontNames(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.font_names, .{});
}

/// Makes an event sequence fire a virtual event (event add).
pub fn eventAdd(ui: *Ui, name: []const u8, sequence: []const u8) Error!void {
    return ui.runCall(calls.event_add, types.Virtual{ .name = name, .sequence = sequence });
}

/// Removes each sequence of a virtual event (event delete).
pub fn eventDelete(ui: *Ui, name: []const u8) Error!void {
    return ui.runCall(calls.event_delete, types.VirtualName{ .name = name });
}

/// The virtual events, as a list (event info).
pub fn eventInfo(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.event_info, .{});
}

/// The windows with a grab, as a list (grab current).
pub fn grabCurrent(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.grab_current, .{});
}

/// Adds the options of a file to the option database (option readfile).
pub fn optionReadfile(ui: *Ui, file: []const u8) Error!void {
    return ui.runCall(calls.option_readfile, types.FileArg{ .file = file });
}

/// The widget that owns the PRIMARY selection, or an empty text (selection own).
pub fn selectionOwn(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.selection_own, .{});
}

/// The facts of a picture: its size and its parts, as a dict (ztk::draw info).
pub fn drawInfo(ui: *Ui, name: []const u8) Error![]const u8 {
    return ui.runCall(calls.draw_info, types.Name{ .name = name });
}

/// The game controllers, as a list (ztk::game pad list).
pub fn gamePadList(ui: *Ui) Error![]const u8 {
    return ui.runCall(calls.game_pad_list, .{});
}

/// Shows a native alert of iOS with a title, a message, and buttons (ztk::ios::alert).
pub fn iosAlert(ui: *Ui, o: types.NativeAlert) Error![]const u8 {
    return ui.runCall(calls.ios_alert, o);
}

/// Shows a screen or a stack as the root of the app (ztk::ios::app root).
pub fn iosAppRoot(ui: *Ui, object: []const u8) Error!void {
    return ui.runCall(calls.ios_app_root, types.ObjectArg{ .object = object });
}

/// Makes a native button of iOS, and gives its object (ztk::ios::Button new).
pub fn iosButtonNew(ui: *Ui, o: types.NativeButton) Error![]const u8 {
    return ui.runCall(calls.ios_button_new, o);
}

/// Makes a native date picker of iOS, and gives its object (ztk::ios::DatePicker new).
pub fn iosDatepickerNew(ui: *Ui, o: types.NativeDatePicker) Error![]const u8 {
    return ui.runCall(calls.ios_datepicker_new, o);
}

/// Makes a native image view of iOS, and gives its object (ztk::ios::Image new).
pub fn iosImageNew(ui: *Ui, o: types.NativeImage) Error![]const u8 {
    return ui.runCall(calls.ios_image_new, o);
}

/// Makes a native label of iOS, and gives its object (ztk::ios::Label new).
pub fn iosLabelNew(ui: *Ui, o: types.NativeLabel) Error![]const u8 {
    return ui.runCall(calls.ios_label_new, o);
}

/// Makes a native list screen of iOS, and gives its object (ztk::ios::ListScreen new).
pub fn iosListscreenNew(ui: *Ui, o: types.NativeScreen) Error![]const u8 {
    return ui.runCall(calls.ios_listscreen_new, o);
}

/// Makes a native navigation stack of iOS with a root screen, and gives its object (ztk::ios::NavigationStack new).
pub fn iosNavigationstackNew(ui: *Ui, object: []const u8) Error![]const u8 {
    return ui.runCall(calls.ios_navigationstack_new, types.ObjectArg{ .object = object });
}

/// Shows the photo picker of iOS (ztk::ios::photos).
pub fn iosPhotos(ui: *Ui, o: types.NativePhotos) Error!void {
    return ui.runCall(calls.ios_photos, o);
}

/// Makes a native picker of iOS, and gives its object (ztk::ios::Picker new).
pub fn iosPickerNew(ui: *Ui, o: types.NativeChoice) Error![]const u8 {
    return ui.runCall(calls.ios_picker_new, o);
}

/// Makes a native screen of iOS, and gives its object (ztk::ios::Screen new).
pub fn iosScreenNew(ui: *Ui, o: types.NativeScreen) Error![]const u8 {
    return ui.runCall(calls.ios_screen_new, o);
}

/// Makes a native slider of iOS, and gives its object (ztk::ios::Slider new).
pub fn iosSliderNew(ui: *Ui, o: types.NativeSlider) Error![]const u8 {
    return ui.runCall(calls.ios_slider_new, o);
}

/// Makes a native segmented control of iOS, and gives its object (ztk::ios::Segmented new).
pub fn iosSegmentedNew(ui: *Ui, o: types.NativeChoice) Error![]const u8 {
    return ui.runCall(calls.ios_segmented_new, o);
}

/// Makes a native stack of iOS, and gives its object (ztk::ios::Stack new).
pub fn iosStackNew(ui: *Ui, o: types.NativeStack) Error![]const u8 {
    return ui.runCall(calls.ios_stack_new, o);
}

/// Makes a native switch of iOS, and gives its object (ztk::ios::Switch new).
pub fn iosSwitchNew(ui: *Ui, o: types.NativeSwitch) Error![]const u8 {
    return ui.runCall(calls.ios_switch_new, o);
}

/// Makes a native tab screen of iOS, and gives its object (ztk::ios::TabScreen new).
pub fn iosTabscreenNew(ui: *Ui, o: types.NativeTabs) Error![]const u8 {
    return ui.runCall(calls.ios_tabscreen_new, o);
}

/// Makes a native text field of iOS, and gives its object (ztk::ios::TextField new).
pub fn iosTextfieldNew(ui: *Ui, o: types.NativeTextField) Error![]const u8 {
    return ui.runCall(calls.ios_textfield_new, o);
}

/// Makes a native text view of iOS, and gives its object (ztk::ios::TextView new).
pub fn iosTextviewNew(ui: *Ui, o: types.NativeTextView) Error![]const u8 {
    return ui.runCall(calls.ios_textview_new, o);
}

/// Shows a native alert of Android with a title, a message, and buttons (ztk::android::alert).
pub fn androidAlert(ui: *Ui, o: types.NativeAlert) Error![]const u8 {
    return ui.runCall(calls.android_alert, o);
}

/// Shows a screen or a stack as the root of the app (ztk::android::app root).
pub fn androidAppRoot(ui: *Ui, object: []const u8) Error!void {
    return ui.runCall(calls.android_app_root, types.ObjectArg{ .object = object });
}

/// Makes a native button of Android, and gives its object (ztk::android::Button new).
pub fn androidButtonNew(ui: *Ui, o: types.NativeButton) Error![]const u8 {
    return ui.runCall(calls.android_button_new, o);
}

/// Makes a native date picker of Android, and gives its object (ztk::android::DatePicker new).
pub fn androidDatepickerNew(ui: *Ui, o: types.NativeDatePicker) Error![]const u8 {
    return ui.runCall(calls.android_datepicker_new, o);
}

/// Makes a native image view of Android, and gives its object (ztk::android::Image new).
pub fn androidImageNew(ui: *Ui, o: types.NativeImage) Error![]const u8 {
    return ui.runCall(calls.android_image_new, o);
}

/// Makes a native label of Android, and gives its object (ztk::android::Label new).
pub fn androidLabelNew(ui: *Ui, o: types.NativeLabel) Error![]const u8 {
    return ui.runCall(calls.android_label_new, o);
}

/// Makes a native list screen of Android, and gives its object (ztk::android::ListScreen new).
pub fn androidListscreenNew(ui: *Ui, o: types.NativeScreen) Error![]const u8 {
    return ui.runCall(calls.android_listscreen_new, o);
}

/// Makes a native navigation stack of Android with a root screen, and gives its object (ztk::android::NavigationStack new).
pub fn androidNavigationstackNew(ui: *Ui, object: []const u8) Error![]const u8 {
    return ui.runCall(calls.android_navigationstack_new, types.ObjectArg{ .object = object });
}

/// Shows the photo picker of Android (ztk::android::photos).
pub fn androidPhotos(ui: *Ui, o: types.NativePhotos) Error!void {
    return ui.runCall(calls.android_photos, o);
}

/// Makes a native picker of Android, and gives its object (ztk::android::Picker new).
pub fn androidPickerNew(ui: *Ui, o: types.NativeChoice) Error![]const u8 {
    return ui.runCall(calls.android_picker_new, o);
}

/// Makes a native screen of Android, and gives its object (ztk::android::Screen new).
pub fn androidScreenNew(ui: *Ui, o: types.NativeScreen) Error![]const u8 {
    return ui.runCall(calls.android_screen_new, o);
}

/// Makes a native segmented control of Android, and gives its object (ztk::android::Segmented new).
pub fn androidSegmentedNew(ui: *Ui, o: types.NativeChoice) Error![]const u8 {
    return ui.runCall(calls.android_segmented_new, o);
}

/// Makes a native stack of Android, and gives its object (ztk::android::Stack new).
pub fn androidStackNew(ui: *Ui, o: types.NativeStack) Error![]const u8 {
    return ui.runCall(calls.android_stack_new, o);
}

/// Makes a native switch of Android, and gives its object (ztk::android::Switch new).
pub fn androidSwitchNew(ui: *Ui, o: types.NativeSwitch) Error![]const u8 {
    return ui.runCall(calls.android_switch_new, o);
}

/// Makes a native tab screen of Android, and gives its object (ztk::android::TabScreen new).
pub fn androidTabscreenNew(ui: *Ui, o: types.NativeTabs) Error![]const u8 {
    return ui.runCall(calls.android_tabscreen_new, o);
}

/// Makes a native text field of Android, and gives its object (ztk::android::TextField new).
pub fn androidTextfieldNew(ui: *Ui, o: types.NativeTextField) Error![]const u8 {
    return ui.runCall(calls.android_textfield_new, o);
}

/// Makes a native text view of Android, and gives its object (ztk::android::TextView new).
pub fn androidTextviewNew(ui: *Ui, o: types.NativeTextView) Error![]const u8 {
    return ui.runCall(calls.android_textview_new, o);
}

/// Makes a native screen of iOS that shows the Tk widgets, and gives its object (ztk::ios::TkScreen new).
pub fn iosTkscreenNew(ui: *Ui, o: types.NativeScreen) Error![]const u8 {
    return ui.runCall(calls.ios_tkscreen_new, o);
}

/// Uses a menu as the menu of the icon of the app in the Dock (ztk::mac::dockmenu).
pub fn macDockmenu(ui: *Ui, menu: Widget) Error!void {
    return ui.runCall(calls.mac_dockmenu, types.MenuArg{ .menu = menu });
}

/// Shows the share sheet of the system with a text, a URL, or a file (ztk::share::sheet show).
pub fn shareSheetShow(ui: *Ui, o: types.ShareSheet) Error!void {
    return ui.runCall(calls.share_sheet_show, o);
}

/// The object of the wasm module for an item of a canvas (ztk::wasm::item).
pub fn wasmItem(ui: *Ui, canvas: Widget, id: []const u8) Error![]const u8 {
    return ui.runCall(calls.wasm_item, types.CanvasRef{ .canvas = canvas, .id = id });
}

/// Runs a wasm app from a file (ztk::wasm::run).
pub fn wasmRun(ui: *Ui, file: []const u8) Error!void {
    return ui.runCall(calls.wasm_run, types.WasmRun{ .file = file });
}

/// Runs a wasm app with its frame and its compute limit (ztk::wasm::run -in).
pub fn wasmRunWith(ui: *Ui, o: types.WasmRun) Error!void {
    return ui.runCall(calls.wasm_run, o);
}

/// The view of the wasm app with the id (ztk::wasm::view).
pub fn wasmView(ui: *Ui, id: []const u8) Error![]const u8 {
    return ui.runCall(calls.wasm_view, types.Id{ .id = id });
}

/// The widget of the wasm app with the id (ztk::wasm::widget).
pub fn wasmWidget(ui: *Ui, id: []const u8) Error![]const u8 {
    return ui.runCall(calls.wasm_widget, types.WasmId{ .id = id });
}

/// The widget of the wasm app in a frame with the id (ztk::wasm::widget -in).
pub fn wasmWidgetIn(ui: *Ui, frame: []const u8, id: []const u8) Error![]const u8 {
    return ui.runCall(calls.wasm_widget, types.WasmId{ .id = id, .in = frame });
}

/// Makes the app open the files of an extension (ztk::win::fileassoc add).
pub fn winFileassocAdd(ui: *Ui, o: types.FileAssoc) Error!void {
    return ui.runCall(calls.win_fileassoc_add, o);
}

/// Removes the entry of the app for an extension (ztk::win::fileassoc remove).
pub fn winFileassocRemove(ui: *Ui, extension: []const u8) Error!void {
    return ui.runCall(calls.win_fileassoc_remove, types.Extension{ .extension = extension });
}

/// Sets the tasks of the jump list of the app, as a list (ztk::win::jumplist).
pub fn winJumplist(ui: *Ui, list: []const u8) Error!void {
    return ui.runCall(calls.win_jumplist, types.ListArg{ .list = list });
}
