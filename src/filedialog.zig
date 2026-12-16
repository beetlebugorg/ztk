//! The file dialogs of Tk on the native dialogs of the backend:
//! `tk_getOpenFile`, `tk_getSaveFile`, and `tk_chooseDirectory`, with the
//! options and the results of their manual pages. The commands exist
//! when the backend has `fileDialog`. The dialogs that ztk draws for the
//! other backends are task 17 of the widget stage.
//!
//! A backend can show some kinds only (`Platform.file_dialogs`): iOS
//! shows the document picker for an open, and the dialogs that ztk draws
//! (`library/dialogs.tcl`) are the others.
//!
//! The paths of the backend are paths of the host, and the script gets
//! the paths of its file commands (`scriptpaths.zig`): in the jail of a
//! root folder, the path from the root.
//!
//! A dialog gives paths, so it needs the file capability of ztcl, as
//! decision D19 of the plan says. `-filetypes` becomes the filters of the
//! backend: a pattern `.txt` is `*.txt`, and `*` stays. An open gives a
//! path, or a list of paths with `-multiple`, and a cancel gives an empty
//! string. `-typevariable` gets the name of the filter that was chosen.
//! `-message` and `-mustexist` exist for the scripts of Tk: the dialogs of
//! Windows show no message, and a folder that a dialog gives exists.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("options.zig");
const ztcl = @import("ztcl");
const paths = @import("scriptpaths.zig");
const App = @import("app.zig").App;
const plat = @import("platform/platform.zig");
const answer_var = @import("inject.zig").answer_var;
const Value = ztcl.Value;

const open_options = [_][]const u8{ "-defaultextension", "-filetypes", "-initialdir", "-initialfile", "-message", "-multiple", "-parent", "-title", "-typevariable" };
const save_options = [_][]const u8{ "-confirmoverwrite", "-defaultextension", "-filetypes", "-initialdir", "-initialfile", "-message", "-parent", "-title", "-typevariable" };
const dir_options = [_][]const u8{ "-initialdir", "-mustexist", "-parent", "-title" };
// With the windowing system aqua, the options of the dialogs of Tk on
// macOS, in their order, with -command (ztk#1851).
const aqua_open = [_][]const u8{ "-defaultextension", "-filetypes", "-initialdir", "-initialfile", "-message", "-multiple", "-parent", "-title", "-typevariable", "-command" };
const aqua_save = [_][]const u8{ "-defaultextension", "-filetypes", "-initialdir", "-initialfile", "-message", "-parent", "-title", "-typevariable", "-command", "-confirmoverwrite" };
const aqua_dir = [_][]const u8{ "-initialdir", "-message", "-mustexist", "-parent", "-title", "-command" };
// Tk 9 on macOS gives the options in the order of their names.
const aqua9_open = [_][]const u8{ "-command", "-defaultextension", "-filetypes", "-initialdir", "-initialfile", "-message", "-multiple", "-parent", "-title", "-typevariable" };
const aqua9_save = [_][]const u8{ "-command", "-confirmoverwrite", "-defaultextension", "-filetypes", "-initialdir", "-initialfile", "-message", "-parent", "-title", "-typevariable" };
const aqua9_dir = [_][]const u8{ "-command", "-initialdir", "-message", "-mustexist", "-parent", "-title" };

fn aqua(it: *ztcl.Interp) bool {
    return std.mem.eql(u8, @import("wm.zig").windowingOf(App.of(it)), "aqua");
}

pub fn register(app: *App) !void {
    if (!app.platform.hasFileDialog()) return;
    const it = app.it;
    const kinds = app.platform.file_dialogs;
    if (kinds.open) try it.register("tk_getOpenFile", cmdOpen);
    if (kinds.save) try it.register("tk_getSaveFile", cmdSave);
    if (kinds.folder) try it.register("tk_chooseDirectory", cmdDir);
}

fn cmdOpen(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return withCommand(it, argv, .open, if (aqua(it)) (if (it.tcl9()) &aqua9_open else &aqua_open) else &open_options);
}

fn cmdSave(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return withCommand(it, argv, .save, if (aqua(it)) (if (it.tcl9()) &aqua9_save else &aqua_save) else &save_options);
}

fn cmdDir(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return withCommand(it, argv, .folder, if (aqua(it)) (if (it.tcl9()) &aqua9_dir else &aqua_dir) else &dir_options);
}

/// The text of the list of options for the message of a bad option.
fn optionList(a: std.mem.Allocator, names: []const []const u8) ![]u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    for (names, 0..) |n, i| {
        if (i > 0) try out.appendSlice(a, if (i + 1 == names.len) ", or " else ", ");
        try out.appendSlice(a, n);
    }
    return out.items;
}

/// The filters of a value of `-filetypes`: a list of {name patterns ?mactypes?}.
fn parseFilters(it: *ztcl.Interp, a: std.mem.Allocator, v: Value) ztcl.Error![]plat.FileDialog.Filter {
    const types = try it.list(v);
    var out = a.alloc(plat.FileDialog.Filter, types.len) catch return error.OutOfMemory;
    for (types, 0..) |tv, i| {
        const parts = try it.list(tv);
        if (parts.len < 2 or parts.len > 3) return it.fail("bad file type \"{s}\", should be \"typeName {{extension ?extensions ...?}} ?{{macType ?macTypes ...?}}?\"", .{try it.str(tv)});
        // A type of the Mac is four characters, as Tk checks on each platform.
        if (parts.len == 3) for (try it.list(parts[2])) |mv| {
            const m = try it.str(mv);
            const n = std.unicode.utf8CountCodepoints(m) catch m.len;
            if (n != 4) return it.fail("bad Macintosh file type \"{s}\"", .{m});
        };
        const pats = try it.list(parts[1]);
        var list = a.alloc([]const u8, pats.len) catch return error.OutOfMemory;
        for (pats, 0..) |pv, k| {
            const p = try it.str(pv);
            list[k] = if (p.len > 0 and p[0] == '.') (std.fmt.allocPrint(a, "*{s}", .{p}) catch return error.OutOfMemory) else p;
        }
        out[i] = .{ .name = try it.str(parts[0]), .patterns = list };
    }
    return out;
}

/// Runs the dialog, then the command of -command with its result, at the
/// global level, as Tk on macOS does.
fn withCommand(it: *ztcl.Interp, argv: []const Value, kind: plat.FileDialog.Kind, names: []const []const u8) ztcl.Error!Value {
    var command: ?Value = null;
    const r = try run(it, argv, kind, names, &command);
    const c = command orelse return r;
    if ((try it.str(c)).len == 0) return r;
    const a = it.alloc();
    var words: std.ArrayListUnmanaged(Value) = .empty;
    try words.appendSlice(a, try it.list(c));
    try words.append(a, r);
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
    }
    _ = try it.evalWords(words.items);
    return r;
}

fn run(it: *ztcl.Interp, argv: []const Value, kind: plat.FileDialog.Kind, names: []const []const u8, command: *?Value) ztcl.Error!Value {
    const app = App.of(it);
    const a = it.alloc();
    var opts: plat.FileDialog = .{ .kind = kind };
    var typevar: ?[]const u8 = null;
    var i: usize = 1;
    while (i < argv.len) : (i += 2) {
        const name = try it.str(argv[i]);
        const which = for (names, 0..) |n, k| {
            if (std.mem.eql(u8, n, name)) break k;
        } else return options.failCode(it, "TK LOOKUP OPTION", name, "bad option \"{s}\": must be {s}", .{ name, optionList(a, names) catch return error.OutOfMemory });
        if (i + 1 >= argv.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        const v = argv[i + 1];
        const s = try it.str(v);
        const opt = names[which];
        if (std.mem.eql(u8, opt, "-defaultextension")) {
            opts.default_ext = if (s.len > 0 and s[0] == '.') s[1..] else s;
        } else if (std.mem.eql(u8, opt, "-filetypes")) {
            opts.filters = try parseFilters(it, a, v);
        } else if (std.mem.eql(u8, opt, "-initialdir")) {
            opts.initial_dir = s;
        } else if (std.mem.eql(u8, opt, "-initialfile")) {
            opts.initial_file = s;
        } else if (std.mem.eql(u8, opt, "-multiple")) {
            opts.multiple = @import("options.zig").parseBool(s) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{s});
        } else if (std.mem.eql(u8, opt, "-confirmoverwrite")) {
            opts.confirm_overwrite = @import("options.zig").parseBool(s) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{s});
        } else if (std.mem.eql(u8, opt, "-mustexist")) {
            _ = @import("options.zig").parseBool(s) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{s});
        } else if (std.mem.eql(u8, opt, "-parent")) {
            const w = app.find(s) orelse return @import("options.zig").badWindow(it, s);
            opts.parent = app.winOf(w.toplevel());
        } else if (std.mem.eql(u8, opt, "-title")) {
            opts.title = s;
        } else if (std.mem.eql(u8, opt, "-typevariable")) {
            typevar = s;
        } else if (std.mem.eql(u8, opt, "-command")) {
            command.* = v;
        }
        // -message has no place in the dialogs of Windows.
    }
    if (it.capabilities & @backingInt(ztcl.interp.Capability.file) == 0) return it.fail("the file dialogs need the file capability", .{});
    if (opts.parent == null) opts.parent = app.window;
    // The answer of `ztk::inject TOP dialog` (inject.zig) in place of the dialog.
    if (try it.getVarOpt(answer_var)) |v| {
        const items = try it.list(v);
        const got = a.alloc(Value, items.len) catch return error.OutOfMemory;
        for (items, got) |x, *g| g.* = .{ .str = try a.dupe(u8, try it.str(x)) };
        _ = it.unsetVar(answer_var) catch {};
        if (kind == .open and opts.multiple) return ztcl.value.newList(a, got);
        return if (got.len == 0) Value.empty else got[0];
    }
    const result = app.platform.fileDialog(app.gpa, &opts) orelse return Value.empty;
    defer result.deinit(app.gpa);
    if (typevar) |name| if (result.filter) |f| if (f < opts.filters.len) {
        _ = try it.setVar(name, .{ .str = try a.dupe(u8, opts.filters[f].name) });
    };
    if (kind == .open and opts.multiple) {
        const list = a.alloc(Value, result.paths.len) catch return error.OutOfMemory;
        for (result.paths, list) |p, *lv| lv.* = .{ .str = try a.dupe(u8, try paths.toScript(it, p)) };
        return ztcl.value.newList(a, list);
    }
    if (result.paths.len == 0) return Value.empty;
    return .{ .str = try a.dupe(u8, try paths.toScript(it, result.paths[0])) };
}
