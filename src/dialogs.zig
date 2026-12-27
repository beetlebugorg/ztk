//! The dialogs that ztk draws: `src/library/dialogs.tcl` has
//! `tk_messageBox`, `tk_dialog`, `tk_chooseColor`, `tk_getOpenFile`,
//! `tk_getSaveFile`, and `tk_chooseDirectory`, as Tcl on the widgets of
//! ztk. `ztk::toast` is in Zig (`toast.zig`). A file dialog command that
//! a backend with native dialogs registered (`filedialog.zig`) stays.
//!
//! A backend with `messageBox` gets `::ztk::priv::nativemessagebox`:
//! `tk_messageBox` checks its options, then calls the command, which
//! runs the native box and gives the name of the button. A backend with
//! `colorDialog` gets `::ztk::priv::nativecolor` for `tk_chooseColor`
//! in the same way. A backend with `fontDialog` gets
//! `::ztk::priv::nativefont` for `tk fontchooser show`
//! (`library/tk.tcl`). A backend with `fontPanel`, a font panel that
//! stays open, gets `::ztk::priv::fontpanel show|hide` in its place: each
//! `font_panel` event of the backend calls `::ztk::priv::tk_fontpanel`
//! with `changed FONT` or `closed`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const plat = @import("platform/platform.zig");
const Value = ztcl.Value;
const bind = @import("bind.zig");
const event = @import("base/event.zig");

const script = @embedFile("library/dialogs.tcl");
const motif = @embedFile("library/xmfbox.tcl");

/// The procs of `script` and `motif`. Each one is first a native stub
/// that loads the two scripts and calls the proc again, as the tclIndex
/// of Tk loads a proc at its first call: an app that opens no dialog
/// does not keep their 75 KB of procs (ztk#2449). The test "dialogs: a stub
/// names each proc of the scripts" checks the list.
pub const procs = [_][]const u8{
    "tk::MotifFDialog",
    "tk::MotifFDialog_Absolute",
    "tk::MotifFDialog_ActivateDList",
    "tk::MotifFDialog_ActivateFEnt",
    "tk::MotifFDialog_ActivateFList",
    "tk::MotifFDialog_ActivateSEnt",
    "tk::MotifFDialog_Bare",
    "tk::MotifFDialog_BrowseDList",
    "tk::MotifFDialog_BrowseFList",
    "tk::MotifFDialog_Build",
    "tk::MotifFDialog_Create",
    "tk::MotifFDialog_Data",
    "tk::MotifFDialog_FilterCmd",
    "tk::MotifFDialog_Gone",
    "tk::MotifFDialog_InterpFilter",
    "tk::MotifFDialog_Join",
    "tk::MotifFDialog_LoadFiles",
    "tk::MotifFDialog_OkCmd",
    "tk::MotifFDialog_Split",
    "tk::MotifFDialog_Sub",
    "tk::MotifFDialog_Update",
    "tk::dialog::color::HandleRGBEntry",
    "ztk::dialog::Buttons",
    "ztk::dialog::ColorBox",
    "ztk::dialog::ColorDone",
    "ztk::dialog::ColorHex",
    "ztk::dialog::ColorScale",
    "ztk::dialog::ColorSet",
    "ztk::dialog::Count",
    "ztk::dialog::Cycle",
    "ztk::dialog::DevicePick",
    "ztk::dialog::DialogReturn",
    "ztk::dialog::DropScrim",
    "ztk::dialog::FileBox",
    "ztk::dialog::FileComplete",
    "ztk::dialog::FileCrumbs",
    "ztk::dialog::FileDevice",
    "ztk::dialog::FileDialog",
    "ztk::dialog::FileFilter",
    "ztk::dialog::FileGo",
    "ztk::dialog::FileIcons",
    "ztk::dialog::FileList",
    "ztk::dialog::FileOk",
    "ztk::dialog::FileOpen",
    "ztk::dialog::FileOrder",
    "ztk::dialog::FilePick",
    "ztk::dialog::FilePlace",
    "ztk::dialog::FilePlaces",
    "ztk::dialog::FileRow",
    "ztk::dialog::FileSize",
    "ztk::dialog::FileSort",
    "ztk::dialog::FileTime",
    "ztk::dialog::FileUp",
    "ztk::dialog::Filters",
    "ztk::dialog::FontApply",
    "ztk::dialog::FontEnd",
    "ztk::dialog::FontGone",
    "ztk::dialog::FontHide",
    "ztk::dialog::FontPath",
    "ztk::dialog::FontPick",
    "ztk::dialog::FontReturn",
    "ztk::dialog::FontSample",
    "ztk::dialog::FontShow",
    "ztk::dialog::FontSync",
    "ztk::dialog::FontTyped",
    "ztk::dialog::FontValue",
    "ztk::dialog::Fs",
    "ztk::dialog::Gone",
    "ztk::dialog::InWindow",
    "ztk::dialog::Layered",
    "ztk::dialog::Mc",
    "ztk::dialog::MessageBox",
    "ztk::dialog::MessageOptions",
    "ztk::dialog::MessageRun",
    "ztk::dialog::Name",
    "ztk::dialog::NeedFiles",
    "ztk::dialog::Options",
    "ztk::dialog::SaveExt",
    "ztk::dialog::Scroll",
    "ztk::dialog::StartDir",
    "ztk::dialog::Toplevel",
    "ztk::dialog::Trap",
    "ztk::dialog::Wait",
    "ztk::dialog::tk_chooseColor",
    "ztk::dialog::tk_chooseDirectory",
    "ztk::dialog::tk_dialog",
    "ztk::dialog::tk_getOpenFile",
    "ztk::dialog::tk_getSaveFile",
    "ztk::dialog::tk_messageBox",
};

pub fn register(app: *App) !void {
    const it = app.it;
    if (app.platform.hasMessageBox()) try it.register("ztk::priv::nativemessagebox", cmdNative);
    if (app.platform.hasColorDialog()) try it.register("ztk::priv::nativecolor", cmdColor);
    if (app.platform.hasFontPanel()) {
        try it.register("ztk::priv::fontpanel", cmdPanel);
    } else if (app.platform.hasFontDialog()) try it.register("ztk::priv::nativefont", cmdFont);
    try @import("toast.zig").register(it);
    try it.register("ztk::priv::loaddialogs", cmdLoad);
    // A command of the backend with the same name stays.
    for (procs) |n| if (it.findCommand(n) == null) try it.register(n, cmdStub);
    // The namespaces are there from the start, as in Tk: a script can make
    // a proc in them before the first use of a dialog.
    _ = try it.eval("namespace eval ::ztk::dialog {}; namespace eval ::tk::dialog::color {}; namespace eval ::tk::dialog::file {}");
    // The commands of a backend with native dialogs stay as they are.
    const native = [_]bool{ false, it.findCommand("ztk::priv::nativemessagebox") != null, it.findCommand("ztk::priv::nativecolor") != null, it.findCommand("tk_getOpenFile") != null };
    for (commands) |c| if (!native[@backingInt(c.but)] and it.findCommand(c.name) == null) {
        _ = try it.eval(try std.fmt.allocPrint(it.alloc(), "proc ::{s} {{{s}}} {{tailcall ::ztk::dialog::{s}}}", .{ c.name, c.args, c.call }));
    };
    // With the font dialog of ztk, these are procs from the start, as in
    // wish on X11, where the tests of Tk look for Configure.
    if (it.findCommand("ztk::priv::nativefont") == null and it.findCommand("ztk::priv::fontpanel") == null) _ = try it.eval(
        \\namespace eval ::tk::fontchooser {}
        \\proc ::tk::fontchooser::Configure {args} { return [::ztk::priv::tk_fontchooser configure {*}$args] }
        \\proc ::tk::fontchooser::Show {} { return [::ztk::priv::tk_fontchooser show] }
        \\proc ::tk::fontchooser::Hide {} { return [::ztk::priv::tk_fontchooser hide] }
    );
}

/// The commands of the dialogs, with their arguments and their call. Each
/// one is a Tcl proc from the start, as in Tk: a script finds it with
/// `info procs`, and can rename it and put a proc of its own there. The
/// proc calls a proc of `script` by a name that does not change, so a
/// renamed one still works (ztk#2510).
///
/// The last three are the dialogs in Tcl of Tk on X11, where the scripts
/// and the tests of Tk find them. Tk on Windows and macOS has none, and
/// ztk has each one where it draws that dialog itself.
const commands = [_]Command{
    .{ .name = "tk_chooseColor", .call = "tk_chooseColor {*}$args" },
    .{ .name = "tk_chooseDirectory", .call = "tk_chooseDirectory {*}$args" },
    .{ .name = "tk_dialog", .args = "w title text bitmap default args", .call = "tk_dialog $w $title $text $bitmap $default {*}$args" },
    .{ .name = "tk_getOpenFile", .call = "tk_getOpenFile {*}$args" },
    .{ .name = "tk_getSaveFile", .call = "tk_getSaveFile {*}$args" },
    .{ .name = "tk_messageBox", .call = "tk_messageBox {*}$args" },
    .{ .name = "tk::MessageBox", .call = "tk_messageBox {*}$args", .but = .message },
    .{ .name = "tk::dialog::color::", .call = "tk_chooseColor {*}$args", .but = .color },
    .{ .name = "tk::dialog::file::", .args = "type args", .call = "FileDialog $type {*}$args", .but = .file },
};

const Command = struct {
    name: []const u8,
    args: []const u8 = "args",
    call: []const u8,
    /// The native dialog of a backend that leaves the command out.
    but: enum(u8) { never = 0, message = 1, color = 2, file = 3 } = .never,
};

/// A proc of the dialogs before the scripts are loaded: loads them, then
/// calls the command again with the same words.
fn cmdStub(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    _ = try load(it);
    // A script gave the stub another name: the load does not find it.
    const name = try it.str(argv[0]);
    if (it.findCommand(name)) |c| if (isStub(c)) return it.fail("the command \"{s}\" of the dialogs of ztk has another name", .{name});
    return it.evalWords(argv);
}

fn isStub(c: anytype) bool {
    return c.impl == .native and c.impl.native == &cmdStub;
}

/// `::ztk::priv::loaddialogs`: evaluates the scripts of the dialogs one
/// time.
fn cmdLoad(it: *ztcl.Interp, _: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return load(it);
}

fn load(it: *ztcl.Interp) ztcl.Error!Value {
    const app = App.of(it);
    if (app.dialogs_loaded) return Value.empty;
    // A command of the script of the user stays, as in Tk: it waits under
    // another name in its namespace while the scripts run. An error, such
    // as a limit of the caller, can end the load at each step. Then each
    // name that is not back gets its stub again, with no eval, and the
    // next call loads again. The commands that wait stay there until then.
    var state: [procs.len]enum { untouched, taken, back } = @splat(.untouched);
    errdefer for (procs, &state) |n, st| {
        if (st == .taken or it.findCommand(n) == null) it.register(n, cmdStub) catch {};
    };
    const a = it.alloc();
    for (procs, &state) |n, *st| {
        const away = try std.fmt.allocPrint(a, "{s} kept", .{n});
        const old = it.findCommand(away) != null;
        const c = it.findCommand(n);
        if (c != null and !isStub(c.?)) {
            // A script gave the name a new command after a load that failed.
            if (old) _ = try it.eval(try std.fmt.allocPrint(a, "rename {{::{s}}} {{}}", .{away}));
            _ = try it.eval(try std.fmt.allocPrint(a, "rename ::{s} {{::{s}}}", .{ n, away }));
        }
        st.* = .taken;
    }
    _ = try it.eval(script);
    _ = try it.eval(motif);
    for (procs, &state) |n, *st| {
        const away = try std.fmt.allocPrint(a, "{s} kept", .{n});
        const kept = it.findCommand(away) != null;
        // A stub that is left is a proc that the scripts do not make on
        // this platform: no command.
        if (it.findCommand(n)) |c| if (kept or isStub(c)) {
            _ = try it.eval(try std.fmt.allocPrint(a, "rename ::{s} {{}}", .{n}));
        };
        if (kept) _ = try it.eval(try std.fmt.allocPrint(a, "rename {{::{s}}} ::{s}", .{ away, n }));
        st.* = .back;
    }
    app.dialogs_loaded = true;
    return Value.empty;
}

/// `::ztk::priv::nativemessagebox type icon title message detail default parent`
fn cmdNative(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len != 8) return it.wrongArgs("::ztk::priv::nativemessagebox type icon title message detail default parent");
    var opts: plat.MessageBox = .{
        .buttons = std.meta.stringToEnum(plat.MessageBox.Buttons, try it.str(argv[1])) orelse .ok,
        .icon = std.meta.stringToEnum(plat.MessageBox.Icon, try it.str(argv[2])) orelse .info,
        .title = try it.str(argv[3]),
        .message = try it.str(argv[4]),
        .detail = try it.str(argv[5]),
        .default = std.meta.stringToEnum(plat.MessageBox.Button, try it.str(argv[6])) orelse .ok,
    };
    if (app.find(try it.str(argv[7]))) |w| opts.parent = app.winOf(w.toplevel());
    if (opts.parent == null) opts.parent = app.window;
    const b = app.platform.messageBox(&opts) orelse return Value.empty;
    return .{ .str = @tagName(b) };
}

/// `::ztk::priv::nativecolor title r g b parent`: the chosen color as
/// `#rrggbb`, or an empty string for a cancel.
fn cmdColor(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len != 6) return it.wrongArgs("::ztk::priv::nativecolor title r g b parent");
    var rgb: [3]u8 = undefined;
    for (argv[2..5], &rgb) |v, *c| c.* = @intCast(std.math.clamp(try it.int(v), 0, 255));
    var opts: plat.ColorDialog = .{ .title = try it.str(argv[1]), .initial = .{ .r = rgb[0], .g = rgb[1], .b = rgb[2] } };
    if (app.find(try it.str(argv[5]))) |w| opts.parent = app.winOf(w.toplevel());
    if (opts.parent == null) opts.parent = app.window;
    const c = app.platform.colorDialog(app.gpa, &opts) orelse return Value.empty;
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "#{x:0>2}{x:0>2}{x:0>2}", .{ c.r, c.g, c.b }) };
}

/// `::ztk::priv::fontpanel show title family size bold italic underline
/// overstrike parent` shows the font panel of the backend with the font,
/// or gives the open panel the font and the title. `::ztk::priv::fontpanel
/// hide` hides it.
fn cmdPanel(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const usage = "::ztk::priv::fontpanel show title family size bold italic underline overstrike parent | hide";
    if (argv.len == 2 and std.mem.eql(u8, try it.str(argv[1]), "hide")) {
        app.platform.fontPanel(null);
        return Value.empty;
    }
    if (argv.len != 10 or !std.mem.eql(u8, try it.str(argv[1]), "show")) return it.wrongArgs(usage);
    var opts: plat.FontDialog = .{ .title = try it.str(argv[2]), .initial = .{
        .family = try it.str(argv[3]),
        .size = @intCast(std.math.clamp(try it.int(argv[4]), 1, 999)),
        .bold = try it.int(argv[5]) != 0,
        .italic = try it.int(argv[6]) != 0,
        .underline = try it.int(argv[7]) != 0,
        .overstrike = try it.int(argv[8]) != 0,
    } };
    if (app.find(try it.str(argv[9]))) |w| opts.parent = app.winOf(w.toplevel());
    app.platform.fontPanel(&opts);
    return Value.empty;
}

/// A `font_panel` event: `::ztk::priv::tk_fontpanel changed FONT`, with
/// the font as a description (`family size ?style ...?`), or
/// `::ztk::priv::tk_fontpanel closed`.
pub fn handlePanel(app: *App, ev: @FieldType(event.Event, "font_panel")) void {
    const gpa = app.gpa;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    if (ev.closed) return app.callback("::ztk::priv::tk_fontpanel closed");
    var font: std.ArrayList(u8) = .empty;
    defer font.deinit(gpa);
    bind.appendQuoted(gpa, &font, ev.family) catch return;
    font.print(gpa, " {d}", .{ev.size}) catch return;
    if (ev.bold) font.appendSlice(gpa, " bold") catch return;
    if (ev.italic) font.appendSlice(gpa, " italic") catch return;
    if (ev.underline) font.appendSlice(gpa, " underline") catch return;
    if (ev.overstrike) font.appendSlice(gpa, " overstrike") catch return;
    out.appendSlice(gpa, "::ztk::priv::tk_fontpanel changed ") catch return;
    bind.appendQuoted(gpa, &out, font.items) catch return;
    app.callback(out.items);
}

/// `::ztk::priv::nativefont title family size bold italic underline
/// overstrike parent`: the chosen font as a font description (`family
/// size ?style ...?`), or an empty string for a cancel. The size is in
/// points.
fn cmdFont(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len != 9) return it.wrongArgs("::ztk::priv::nativefont title family size bold italic underline overstrike parent");
    var opts: plat.FontDialog = .{ .title = try it.str(argv[1]), .initial = .{
        .family = try it.str(argv[2]),
        .size = @intCast(std.math.clamp(try it.int(argv[3]), 1, 999)),
        .bold = try it.int(argv[4]) != 0,
        .italic = try it.int(argv[5]) != 0,
        .underline = try it.int(argv[6]) != 0,
        .overstrike = try it.int(argv[7]) != 0,
    } };
    if (app.find(try it.str(argv[8]))) |w| opts.parent = app.winOf(w.toplevel());
    if (opts.parent == null) opts.parent = app.window;
    const f = app.platform.fontDialog(app.gpa, &opts) orelse return Value.empty;
    defer app.gpa.free(f.family);
    const a = it.alloc();
    var items: std.ArrayListUnmanaged(Value) = .empty;
    try items.append(a, .{ .str = try a.dupe(u8, f.family) });
    try items.append(a, .{ .int = f.size });
    if (f.bold) try items.append(a, .{ .str = "bold" });
    if (f.italic) try items.append(a, .{ .str = "italic" });
    if (f.underline) try items.append(a, .{ .str = "underline" });
    if (f.overstrike) try items.append(a, .{ .str = "overstrike" });
    return ztcl.value.wrapList(a, try items.toOwnedSlice(a));
}
