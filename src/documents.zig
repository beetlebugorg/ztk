//! The `ztk::documents` command: the controller of the documents of an
//! app, each a `ztk::document` (ztk#2346).
//!
//!     ztk::documents configure ?-types L? ?-opencommand CMD? ?-newcommand CMD?
//!     ztk::documents cget -option
//!     ztk::documents open ?PATH ...?   ;# the names of the documents
//!     ztk::documents new ?TYPE?        ;# the name of the new document
//!     ztk::documents list | current | closeall
//!     ztk::documents find PATH | typeof PATH
//!     ztk::documents recover ?FILE?     ;# the recovery files, or opens one
//!
//! `-types` is a list of dicts, with the keys of the document types of a
//! project (docs/projects.md): name, ext, mime, uti, icon, role. The
//! controller reads name, ext, and role.
//!
//! `open PATH` normalizes the path. A document that has the path already
//! raises its window and is the result. Otherwise the controller finds
//! the type of the path by its extension (an error when no type of the
//! role editor or viewer has it), runs `-opencommand PATH` at the global
//! level, and takes the document of the result. When the result names no
//! document, it takes the last document that the command made, so a
//! command of the native API needs no result. It then runs `NAME open
//! PATH`. When that fails or gives 0, it deletes the document and its
//! window (but not `.`), and the error goes on. `open` with no path asks
//! with `tk_getOpenFile -multiple 1` and the types of the app, and so
//! does `open {}`.
//!
//! `new` runs `-newcommand TYPE`, with the first editor type by default,
//! and takes its document in the same way.
//!
//! `current` is the document of the toplevel of the focus, or the last
//! document. `closeall` runs `NAME close` on each document, and gives 0
//! at the first cancel: an app runs it before it quits.
//!
//! The requests of the system go to `open`: an open-file event of macOS
//! and iOS (App.openEvent) when the app has no `::tk::mac::OpenDocument`,
//! and, at the first idle time after the first `-opencommand`, each word
//! of `::argv` that is a file with the extension of a type. Linux and
//! Windows give the files of a double-click on the command line.
//!
//! The strings of the controller are in the allocator of the App.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("options.zig");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const document = @import("document.zig");
const Recents = @import("recents.zig").Recents;
const recovery = @import("recovery.zig");
const Value = ztcl.Value;

pub const Controller = struct {
    types: []u8 = &.{},
    opencommand: []u8 = &.{},
    newcommand: []u8 = &.{},
    /// `-opencommand` and `-newcommand` when each is a command value of
    /// ztcl (ztcl#2395), held: its text alone does not name the command
    /// (ztk#2247).
    open_held: ?Value = null,
    new_held: ?Value = null,
    /// True after the open of the files of `::argv` is planned.
    argv_planned: bool = false,
    /// The recent documents of the app (`recent`).
    recents: Recents = .{},

    pub fn deinit(c: *Controller, gpa: std.mem.Allocator) void {
        c.recents.deinit(gpa);
        gpa.free(c.types);
        gpa.free(c.opencommand);
        gpa.free(c.newcommand);
        c.* = .{};
    }
};

pub fn register(it: *ztcl.Interp) !void {
    try it.register("ztk::documents", cmdDocuments);
    try it.register("::ztk::priv::documents_argv", cmdArgv);
}

const usage = "configure|cget|open|new|list|current|closeall|find|typeof|recent ?arg ...?";
const option_names = [_][]const u8{ "-types", "-opencommand", "-newcommand" };

pub fn cmdDocuments(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs("ztk::documents " ++ usage);
    const sub = try it.str(argv[1]);
    const eq = std.mem.eql;
    const a = it.alloc();
    if (eq(u8, sub, "configure")) {
        if (argv.len == 2) {
            var out: std.ArrayListUnmanaged(Value) = .empty;
            for (option_names) |o| try out.append(a, try ztcl.value.newList(it.alloc(), &.{ .{ .str = o }, .{ .str = try a.dupe(u8, field(app, o).*) } }));
            return ztcl.value.newList(it.alloc(), out.items);
        }
        if (argv.len == 3) return cgetOf(app, it, argv[2]);
        if (argv.len % 2 != 0) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{try it.str(argv[argv.len - 1])});
        try configure(app, it, argv[2..]);
        return .{ .str = "" };
    }
    if (eq(u8, sub, "cget")) {
        if (argv.len != 3) return it.wrongArgs("ztk::documents cget option");
        return cgetOf(app, it, argv[2]);
    }
    if (eq(u8, sub, "open")) {
        var names: std.ArrayListUnmanaged(Value) = .empty;
        if (argv.len == 2 or (argv.len == 3 and (try it.str(argv[2])).len == 0)) {
            const picked = try it.list(try it.callWords(try openDialogWords(app, it)));
            const paths = try a.dupe(Value, picked);
            for (paths) |p| if (try openPath(app, it, try it.str(p))) |n| try names.append(a, .{ .str = n });
        } else for (argv[2..]) |p| {
            if (try openPath(app, it, try it.str(p))) |n| try names.append(a, .{ .str = n });
        }
        return ztcl.value.newList(it.alloc(), names.items);
    }
    if (eq(u8, sub, "new")) {
        if (argv.len > 3) return it.wrongArgs("ztk::documents new ?type?");
        const ty = if (argv.len == 3) try it.str(argv[2]) else "";
        return .{ .str = try newDocument(app, it, if (ty.len > 0) ty else null) };
    }
    if (eq(u8, sub, "list") or eq(u8, sub, "current") or eq(u8, sub, "closeall")) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::documents {s}\"", .{sub});
        if (eq(u8, sub, "list")) {
            var out: std.ArrayListUnmanaged(Value) = .empty;
            for (app.documents.list.items) |d| if (!d.dead) try out.append(a, .{ .str = try a.dupe(u8, d.name) });
            return ztcl.value.newList(it.alloc(), out.items);
        }
        if (eq(u8, sub, "current")) return .{ .str = try current(app, it) };
        return .{ .int = @intFromBool(try closeAll(app, it)) };
    }
    if (eq(u8, sub, "find") or eq(u8, sub, "typeof")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::documents {s} path\"", .{sub});
        const path = try normalize(it, try it.str(argv[2]));
        if (eq(u8, sub, "find")) {
            const d = try findPath(app, it, path) orelse return .{ .str = "" };
            return .{ .str = try a.dupe(u8, d.name) };
        }
        const ty = try typeOf(app, it, path) orelse return .{ .str = "" };
        return .{ .str = ty.name };
    }
    if (eq(u8, sub, "recent")) return cmdRecent(app, it, argv[2..]);
    if (eq(u8, sub, "recover")) {
        if (argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::documents recover ?file?\"", .{});
        if (argv.len == 3) return .{ .str = try recover(app, it, try it.str(argv[2])) };
        return recoverList(app, it);
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be configure, cget, open, new, list, current, closeall, find, typeof, recent, or recover", .{sub});
}

fn field(app: *App, opt: []const u8) *[]u8 {
    const c = &app.doc_controller;
    if (std.mem.eql(u8, opt, "-types")) return &c.types;
    if (std.mem.eql(u8, opt, "-opencommand")) return &c.opencommand;
    return &c.newcommand;
}

/// The held value of the command field `f`, or null for `-types`.
fn heldSlot(app: *App, f: *[]u8) ?*?Value {
    const c = &app.doc_controller;
    if (f == &c.opencommand) return &c.open_held;
    if (f == &c.newcommand) return &c.new_held;
    return null;
}

/// `cget`: the held command value of an option, else its text.
fn cgetOf(app: *App, it: *ztcl.Interp, opt: Value) ztcl.Error!Value {
    const f = try optionField(app, it, try it.str(opt));
    if (heldSlot(app, f)) |slot| if (slot.*) |v| return v;
    return .{ .str = try it.alloc().dupe(u8, f.*) };
}

fn optionField(app: *App, it: *ztcl.Interp, opt: []const u8) ztcl.Error!*[]u8 {
    for (option_names) |o| if (std.mem.eql(u8, o, opt)) return field(app, o);
    return it.fail("unknown option \"{s}\": must be -types, -opencommand, or -newcommand", .{opt});
}

fn configure(app: *App, it: *ztcl.Interp, args: []const Value) ztcl.Error!void {
    // Check each option and value before a change.
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const opt = try it.str(args[i]);
        _ = try optionField(app, it, opt);
        if (std.mem.eql(u8, opt, "-types")) try checkTypes(it, try it.str(args[i + 1]));
    }
    const gpa = app.gpa;
    i = 0;
    while (i < args.len) : (i += 2) {
        const f = field(app, try it.str(args[i]));
        const v = try gpa.dupe(u8, try it.str(args[i + 1]));
        gpa.free(f.*);
        f.* = v;
        if (heldSlot(app, f)) |slot| {
            const held: ?Value = if (it.holdsCommandValue(args[i + 1])) args[i + 1] else null;
            if (held) |x| try it.hold(x);
            if (slot.*) |x| it.release(x);
            slot.* = held;
        }
    }
    const c = &app.doc_controller;
    if (c.opencommand.len > 0 and !c.argv_planned) {
        c.argv_planned = true;
        _ = try it.callWords(&.{ .{ .str = "after" }, .{ .str = "idle" }, .{ .str = "::ztk::priv::documents_argv" } });
    }
}

const Type = struct { name: []const u8, exts: []const Value, role: []const u8 };

fn checkTypes(it: *ztcl.Interp, text: []const u8) ztcl.Error!void {
    for (try it.list(.{ .str = text })) |item| _ = try parseType(it, item);
}

fn parseType(it: *ztcl.Interp, item: Value) ztcl.Error!Type {
    const words = try it.list(item);
    if (words.len % 2 != 0) return it.fail("a document type is a dict: \"{s}\"", .{try it.str(item)});
    var ty: Type = .{ .name = "", .exts = &.{}, .role = "viewer" };
    var i: usize = 0;
    while (i < words.len) : (i += 2) {
        const k = try it.str(words[i]);
        const v = words[i + 1];
        if (std.mem.eql(u8, k, "name")) {
            ty.name = try it.str(v);
        } else if (std.mem.eql(u8, k, "ext")) {
            ty.exts = try it.list(v);
        } else if (std.mem.eql(u8, k, "role")) {
            ty.role = try it.str(v);
            for ([_][]const u8{ "editor", "viewer", "none" }) |r| {
                if (std.mem.eql(u8, r, ty.role)) break;
            } else return it.fail("bad role \"{s}\": must be editor, viewer, or none", .{ty.role});
        } else if (!(std.mem.eql(u8, k, "mime") or std.mem.eql(u8, k, "uti") or std.mem.eql(u8, k, "icon"))) {
            return it.fail("unknown key \"{s}\": must be name, ext, mime, uti, icon, or role", .{k});
        }
    }
    if (ty.exts.len == 0) return it.fail("a document type needs ext", .{});
    if (ty.name.len == 0) ty.name = try it.str(ty.exts[0]);
    return ty;
}

fn types(app: *App, it: *ztcl.Interp) ztcl.Error![]Type {
    const items = try it.list(.{ .str = try it.alloc().dupe(u8, app.doc_controller.types) });
    const out = try it.alloc().alloc(Type, items.len);
    for (items, out) |item, *ty| ty.* = try parseType(it, item);
    return out;
}

/// The type of an editor or viewer with the extension of `path`.
fn typeOf(app: *App, it: *ztcl.Interp, path: []const u8) ztcl.Error!?Type {
    const base = path[(std.mem.lastIndexOfAny(u8, path, "/\\") orelse return null) + 1 ..];
    const dot = std.mem.lastIndexOfScalar(u8, base, '.') orelse return null;
    const ext = base[dot + 1 ..];
    for (try types(app, it)) |ty| {
        if (std.mem.eql(u8, ty.role, "none")) continue;
        for (ty.exts) |e| if (std.ascii.eqlIgnoreCase(std.mem.trimStart(u8, try it.str(e), "."), ext)) return ty;
    }
    return null;
}

/// The roles of a use of the types: `open` takes an editor or a viewer,
/// `editor` an editor, and `export` an editor or a type with the role
/// `none` (a format that the app writes and does not open).
pub const Use = enum { open, editor, @"export" };

fn fits(ty: Type, use: Use) bool {
    const eq = std.mem.eql;
    return switch (use) {
        .open => !eq(u8, ty.role, "none"),
        .editor => eq(u8, ty.role, "editor"),
        .@"export" => !eq(u8, ty.role, "viewer"),
    };
}

/// The name of the type of `path` for `use`, from its extension.
pub fn typeNameOf(app: *App, it: *ztcl.Interp, path: []const u8, use: Use) ztcl.Error!?[]const u8 {
    if (app.doc_controller.types.len == 0) return null;
    const base = path[if (std.mem.lastIndexOfAny(u8, path, "/\\")) |i| i + 1 else 0..];
    const dot = std.mem.lastIndexOfScalar(u8, base, '.') orelse return null;
    const ext = base[dot + 1 ..];
    for (try types(app, it)) |ty| {
        if (!fits(ty, use)) continue;
        for (ty.exts) |e| if (std.ascii.eqlIgnoreCase(std.mem.trimStart(u8, try it.str(e), "."), ext)) return try it.alloc().dupe(u8, ty.name);
    }
    return null;
}

/// True when the app has the type `name` for an export, or has no types.
pub fn canExport(app: *App, it: *ztcl.Interp, name: []const u8) ztcl.Error!bool {
    if (app.doc_controller.types.len == 0) return true;
    for (try types(app, it)) |ty| if (std.mem.eql(u8, ty.name, name)) return fits(ty, .@"export");
    return false;
}

/// The first extension of the type `name`, with no dot, or "".
pub fn firstExt(app: *App, it: *ztcl.Interp, name: []const u8) ztcl.Error![]const u8 {
    if (app.doc_controller.types.len == 0) return "";
    for (try types(app, it)) |ty| if (std.mem.eql(u8, ty.name, name))
        return it.alloc().dupe(u8, std.mem.trimStart(u8, try it.str(ty.exts[0]), "."));
    return "";
}

/// The `-filetypes` of a file dialog with the types of `use`, the type
/// `first` first: null when the app has none.
pub fn fileTypes(app: *App, it: *ztcl.Interp, use: Use, first: []const u8) ztcl.Error!?Value {
    if (app.doc_controller.types.len == 0) return null;
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(Value) = .empty;
    for (try types(app, it)) |ty| {
        if (!fits(ty, use)) continue;
        var pats: std.ArrayListUnmanaged(Value) = .empty;
        for (ty.exts) |e| try pats.append(a, .{ .str = try std.fmt.allocPrint(a, ".{s}", .{std.mem.trimStart(u8, try it.str(e), ".")}) });
        const item = try ztcl.value.newList(a, &.{ .{ .str = try a.dupe(u8, ty.name) }, try ztcl.value.newList(a, pats.items) });
        if (std.mem.eql(u8, ty.name, first)) try out.insert(a, 0, item) else try out.append(a, item);
    }
    if (out.items.len == 0) return null;
    return try ztcl.value.newList(a, out.items);
}

/// `file normalize PATH`, or the path itself when the app has no file
/// commands.
fn normalize(it: *ztcl.Interp, path: []const u8) ztcl.Error![]const u8 {
    const a = it.alloc();
    const v = it.callWords(&.{ .{ .str = "file" }, .{ .str = "normalize" }, .{ .str = path } }) catch return a.dupe(u8, path);
    return a.dupe(u8, try it.str(v));
}

fn findPath(app: *App, it: *ztcl.Interp, path: []const u8) ztcl.Error!?*document.Document {
    for (app.documents.list.items) |d| {
        if (d.dead or d.path.len == 0) continue;
        if (std.mem.eql(u8, d.path, path) or std.mem.eql(u8, try normalize(it, d.path), path)) return d;
    }
    return null;
}

fn openDialogWords(app: *App, it: *ztcl.Interp) ztcl.Error![]const Value {
    const a = it.alloc();
    var filetypes: std.ArrayListUnmanaged(Value) = .empty;
    var all: std.ArrayListUnmanaged(Value) = .empty;
    for (try types(app, it)) |ty| {
        if (std.mem.eql(u8, ty.role, "none")) continue;
        var pats: std.ArrayListUnmanaged(Value) = .empty;
        for (ty.exts) |e| {
            const p: Value = .{ .str = try std.fmt.allocPrint(a, ".{s}", .{std.mem.trimStart(u8, try it.str(e), ".")}) };
            try pats.append(a, p);
            try all.append(a, p);
        }
        try filetypes.append(a, try ztcl.value.newList(it.alloc(), &.{ .{ .str = try a.dupe(u8, ty.name) }, try ztcl.value.newList(it.alloc(), pats.items) }));
    }
    var words: std.ArrayListUnmanaged(Value) = .empty;
    try words.appendSlice(a, &.{ .{ .str = "tk_getOpenFile" }, .{ .str = "-multiple" }, .{ .str = "1" } });
    if (filetypes.items.len > 1) try filetypes.insert(a, 0, try ztcl.value.newList(it.alloc(), &.{ .{ .str = "Documents" }, try ztcl.value.newList(it.alloc(), all.items) }));
    if (filetypes.items.len > 0) try words.appendSlice(a, &.{ .{ .str = "-filetypes" }, try ztcl.value.newList(it.alloc(), filetypes.items) });
    return words.items;
}

/// Runs the command prefix `cmd` with `word` and gives the name of its
/// document: the result, or the last document that it made.
fn callMaker(app: *App, it: *ztcl.Interp, cmd: []const u8, held: ?Value, opt: []const u8, word: []const u8) ztcl.Error![]const u8 {
    if (cmd.len == 0) return it.fail("ztk::documents has no {s}", .{opt});
    const before = app.documents.list.items.len;
    const v = try callGlobal(it, cmd, held, word);
    const r = try it.str(v);
    if (document.find(it, r)) |d| return it.alloc().dupe(u8, d.name);
    const list = app.documents.list.items;
    if (list.len > before and !list[list.len - 1].dead) return it.alloc().dupe(u8, list[list.len - 1].name);
    return it.fail("{s} made no document", .{opt});
}

fn callGlobal(it: *ztcl.Interp, prefix: []const u8, held: ?Value, word: []const u8) ztcl.Error!Value {
    // A command value is the first word as it is (ztk#2247).
    const words = if (held) |hv| &[_]Value{hv} else try it.list(.{ .str = try it.alloc().dupe(u8, prefix) });
    const all = try it.alloc().alloc(Value, words.len + 1);
    @memcpy(all[0..words.len], words);
    all[words.len] = .{ .str = word };
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
    }
    return it.callWords(all);
}

/// Opens one path: the name of its document, or null on a cancel.
fn openPath(app: *App, it: *ztcl.Interp, path_in: []const u8) ztcl.Error!?[]const u8 {
    const a = it.alloc();
    const path = try normalize(it, path_in);
    if (try findPath(app, it, path)) |d| {
        const name = try a.dupe(u8, d.name);
        if (document.window(d)) |w| raise(it, try a.dupe(u8, w));
        return name;
    }
    if (app.doc_controller.types.len > 0 and try typeOf(app, it, path) == null)
        return it.fail("no document type for \"{s}\"", .{path});
    const before = app.documents.list.items.len;
    const name = try callMaker(app, it, app.doc_controller.opencommand, app.doc_controller.open_held, "-opencommand", path);
    const ok = it.callWords(&.{ .{ .str = name }, .{ .str = "open" }, .{ .str = path } }) catch |e| {
        const msg = try a.dupe(u8, it.str(it.result) catch "");
        drop(app, it, name, before);
        return it.fail("{s}", .{msg}) catch e;
    };
    if ((try it.int(ok)) == 0) {
        drop(app, it, name, before);
        return null;
    }
    return name;
}

fn newDocument(app: *App, it: *ztcl.Interp, type_name: ?[]const u8) ztcl.Error![]const u8 {
    const all = try types(app, it);
    var name: []const u8 = "";
    if (type_name) |n| {
        for (all) |ty| {
            if (std.mem.eql(u8, ty.name, n)) break;
        } else if (all.len > 0) return it.fail("no document type \"{s}\"", .{n});
        name = n;
    } else {
        for (all) |ty| if (std.mem.eql(u8, ty.role, "editor")) {
            name = ty.name;
            break;
        };
    }
    return callMaker(app, it, app.doc_controller.newcommand, app.doc_controller.new_held, "-newcommand", try it.alloc().dupe(u8, name));
}

/// Deletes a document and its window, but not `.`, when the command made
/// it: a document of the list before index `before` stays, as a command
/// can give a document that is open already, such as the one document of
/// an app with one window.
fn drop(app: *App, it: *ztcl.Interp, name: []const u8, before: usize) void {
    const a = it.alloc();
    const d = document.find(it, name) orelse return;
    for (app.documents.list.items[0..@min(before, app.documents.list.items.len)]) |x| if (x == d) return;
    const w = a.dupe(u8, d.window) catch return;
    _ = it.callWords(&.{ .{ .str = "rename" }, .{ .str = name }, .{ .str = "" } }) catch {};
    if (!std.mem.eql(u8, w, ".") and app.widgets.get(w) != null)
        _ = it.callWords(&.{ .{ .str = "destroy" }, .{ .str = w } }) catch {};
}

fn raise(it: *ztcl.Interp, w: []const u8) void {
    _ = it.callWords(&.{ .{ .str = "wm" }, .{ .str = "deiconify" }, .{ .str = w } }) catch {};
    _ = it.callWords(&.{ .{ .str = "raise" }, .{ .str = w } }) catch {};
    _ = it.callWords(&.{ .{ .str = "focus" }, .{ .str = "-force" }, .{ .str = w } }) catch {};
}

fn current(app: *App, it: *ztcl.Interp) ztcl.Error![]const u8 {
    const a = it.alloc();
    const f = try it.str(try it.callWords(&.{.{ .str = "focus" }}));
    if (f.len > 0) {
        const top = try it.str(try it.callWords(&.{ .{ .str = "winfo" }, .{ .str = "toplevel" }, .{ .str = try a.dupe(u8, f) } }));
        const list = app.documents.list.items;
        var i = list.len;
        while (i > 0) {
            i -= 1;
            const d = list[i];
            if (!d.dead and std.mem.eql(u8, d.window, top)) return a.dupe(u8, d.name);
        }
    }
    // A script can replace focus and winfo, so the list is read after them.
    const list = app.documents.list.items;
    var i = list.len;
    while (i > 0) {
        i -= 1;
        if (!list[i].dead) return a.dupe(u8, list[i].name);
    }
    return "";
}

fn closeAll(app: *App, it: *ztcl.Interp) ztcl.Error!bool {
    const a = it.alloc();
    var names: std.ArrayListUnmanaged([]const u8) = .empty;
    for (app.documents.list.items) |d| if (!d.dead) try names.append(a, try a.dupe(u8, d.name));
    for (names.items) |n| {
        if (document.find(it, n) == null) continue;
        const v = try it.callWords(&.{ .{ .str = n }, .{ .str = "close" } });
        if ((try it.int(v)) == 0) return false;
    }
    return true;
}

/// `::ztk::priv::documents_argv`: opens each word of `::argv` that is a
/// file with the extension of a type.
fn cmdArgv(it: *ztcl.Interp, _: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (app.doc_controller.types.len == 0 or app.doc_controller.opencommand.len == 0) return .{ .str = "" };
    const a = it.alloc();
    const argv_v = it.getVar("::argv") catch return .{ .str = "" };
    const words = try a.dupe(Value, try it.list(argv_v));
    for (words) |w| {
        const p = try a.dupe(u8, try it.str(w));
        if (try typeOf(app, it, try normalize(it, p)) == null) continue;
        const is_file = it.callWords(&.{ .{ .str = "file" }, .{ .str = "isfile" }, .{ .str = p } }) catch continue;
        if ((it.int(is_file) catch 0) == 0) continue;
        _ = try openPath(app, it, p);
    }
    return .{ .str = "" };
}

// ---- Recovery files ----

/// The recovery files that no document of this run owns.
fn recoveryEntries(app: *App, it: *ztcl.Interp) ztcl.Error![]recovery.Entry {
    const a = it.alloc();
    const dir = dataDir(app);
    const io = app.io orelse return &.{};
    if (dir.len == 0 or it.capabilities & @backingInt(ztcl.interp.Capability.file) == 0 or !it.fs.host) return &.{};
    return recovery.list(a, io, dir, try document.recoveryBases(app, a));
}

/// `recover`: a list of dicts with the keys `file` and `path`.
fn recoverList(app: *App, it: *ztcl.Interp) ztcl.Error!Value {
    const a = it.alloc();
    const entries = try recoveryEntries(app, it);
    const out = try a.alloc(Value, entries.len);
    for (entries, out) |e, *o| {
        const file = try recovery.filePath(a, dataDir(app), e.data);
        o.* = try ztcl.value.newList(a, &.{ .{ .str = "file" }, .{ .str = file }, .{ .str = "path" }, .{ .str = e.path } });
    }
    return ztcl.value.newList(a, out);
}

/// `recover FILE`: makes a document for the path of the recovery file
/// FILE, with `-opencommand`, or `-newcommand` for an untitled one, and
/// reads FILE into it. Gives the name of the document.
fn recover(app: *App, it: *ztcl.Interp, file: []const u8) ztcl.Error![]const u8 {
    const a = it.alloc();
    const entry = for (try recoveryEntries(app, it)) |e| {
        const full = try recovery.filePath(a, dataDir(app), e.data);
        if (std.mem.eql(u8, full, file)) break e;
    } else return it.fail("no recovery file \"{s}\"", .{file});
    const before = app.documents.list.items.len;
    const name = if (entry.path.len > 0)
        try callMaker(app, it, app.doc_controller.opencommand, app.doc_controller.open_held, "-opencommand", entry.path)
    else
        try newDocument(app, it, null);
    const d = document.find(it, name) orelse return it.fail("{s} made no document", .{if (entry.path.len > 0) "-opencommand" else "-newcommand"});
    document.recoverFrom(d, it, file, entry.path, entry.base, entry.data) catch |e| {
        const msg = try a.dupe(u8, it.str(it.result) catch "");
        drop(app, it, name, before);
        return it.fail("{s}", .{msg}) catch e;
    };
    return name;
}

// ---- Recent documents ----

/// The data folder of the app, where the list of the recent documents
/// keeps: the folder of a phone app, or `tk appdata` on a desktop.
pub fn dataDir(app: *App) []const u8 {
    if (app.platform.app_data.len > 0) return app.platform.app_data;
    return app.desktop_data;
}

fn recents(app: *App) *Recents {
    const r = &app.doc_controller.recents;
    r.load(app.gpa, app.io, dataDir(app));
    return r;
}

/// Writes the list and fills the menus again after a change.
fn recentsChanged(app: *App, it: *ztcl.Interp) void {
    recents(app).save(app.gpa, app.io, dataDir(app)) catch {};
    fillMenus(app, it);
}

/// Adds a path that a document opened or saved.
pub fn noteRecent(app: *App, it: *ztcl.Interp, path: []const u8) void {
    recents(app).add(app.gpa, path) catch return;
    recentsChanged(app, it);
}

fn cmdRecent(app: *App, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    const r = recents(app);
    if (args.len == 0) {
        var out: std.ArrayListUnmanaged(Value) = .empty;
        for (r.paths.items) |p| try out.append(a, .{ .str = try a.dupe(u8, p) });
        return ztcl.value.newList(a, out.items);
    }
    const sub = try it.str(args[0]);
    const eq = std.mem.eql;
    if (eq(u8, sub, "clear")) {
        if (args.len != 1) return it.wrongArgs("ztk::documents recent clear");
        r.clear(app.gpa);
        if (app.platform.hasRecent()) app.platform.recentClear();
        recentsChanged(app, it);
        return .{ .str = "" };
    }
    if (eq(u8, sub, "add") or eq(u8, sub, "remove")) {
        if (args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::documents recent {s} path\"", .{sub});
        const path = try it.str(args[1]);
        if (eq(u8, sub, "add")) {
            try r.add(app.gpa, path);
        } else if (!r.remove(app.gpa, path)) return .{ .str = "" };
        recentsChanged(app, it);
        return .{ .str = "" };
    }
    if (eq(u8, sub, "menu")) {
        if (args.len != 2) return it.wrongArgs("ztk::documents recent menu menu");
        const m = try it.str(args[1]);
        const class = it.callWords(&.{ .{ .str = "winfo" }, .{ .str = "class" }, .{ .str = m } }) catch return @import("options.zig").badWindow(it, m);
        if (!eq(u8, try it.str(class), "Menu")) return it.fail("\"{s}\" is not a menu", .{m});
        var known = false;
        for (app.doc_controller.recents.menus.items) |x| known = known or eq(u8, x, m);
        if (!known) try app.doc_controller.recents.menus.append(app.gpa, try app.gpa.dupe(u8, m));
        try fillMenu(it, r, try a.dupe(u8, m));
        return .{ .str = "" };
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be add, clear, menu, or remove", .{sub});
}

/// The last part of a path.
fn baseName(p: []const u8) []const u8 {
    const t = std.mem.trimEnd(u8, p, "/\\");
    const cut = std.mem.lastIndexOfAny(u8, t, "/\\") orelse return t;
    return t[cut + 1 ..];
}

/// Fills the menu M: an entry for each recent document, which opens it,
/// a separator, and the entry Clear Menu, disabled with no document. Two
/// files with one name show their full paths.
fn fillMenu(it: *ztcl.Interp, r: *const Recents, m: []const u8) ztcl.Error!void {
    const a = it.alloc();
    // A script can have its own command for the path of the menu, and it
    // can change the recent documents: the entries come from a copy.
    const paths = try a.alloc([]const u8, r.paths.items.len);
    for (r.paths.items, paths) |p, *slot| slot.* = try a.dupe(u8, p);
    // The tear-off entry of a menu stays.
    const first = it.callWords(&.{ .{ .str = m }, .{ .str = "type" }, .{ .str = "0" } }) catch Value{ .str = "" };
    const torn = std.mem.eql(u8, it.str(first) catch "", "tearoff");
    _ = try it.callWords(&.{ .{ .str = m }, .{ .str = "delete" }, .{ .str = if (torn) "1" else "0" }, .{ .str = "end" } });
    for (paths) |p| {
        var same: usize = 0;
        for (paths) |q| same += @intFromBool(std.mem.eql(u8, baseName(p), baseName(q)));
        const label = if (same > 1) p else baseName(p);
        const cmd = try ztcl.value.newList(a, &.{ .{ .str = "ztk::documents" }, .{ .str = "open" }, .{ .str = p } });
        _ = try it.callWords(&.{ .{ .str = m }, .{ .str = "add" }, .{ .str = "command" }, .{ .str = "-label" }, .{ .str = label }, .{ .str = "-command" }, cmd });
    }
    if (paths.len > 0) _ = try it.callWords(&.{ .{ .str = m }, .{ .str = "add" }, .{ .str = "separator" } });
    _ = try it.callWords(&.{ .{ .str = m }, .{ .str = "add" }, .{ .str = "command" }, .{ .str = "-label" }, .{ .str = "Clear Menu" }, .{ .str = "-command" }, .{ .str = "ztk::documents recent clear" }, .{ .str = "-state" }, .{ .str = if (paths.len > 0) "normal" else "disabled" } });
}

/// Fills each menu of `recent menu` again, and forgets a menu that is
/// gone.
fn fillMenus(app: *App, it: *ztcl.Interp) void {
    const c = &app.doc_controller.recents;
    var i: usize = 0;
    while (i < c.menus.items.len) {
        const m = c.menus.items[i];
        if (app.widgets.get(m) == null) {
            app.gpa.free(c.menus.orderedRemove(i));
            continue;
        }
        fillMenu(it, c, it.alloc().dupe(u8, m) catch return) catch {};
        i += 1;
    }
}

/// An open-file request of the system: `ztk::documents open PATH` when
/// the app has an `-opencommand`.
pub fn wantsOpen(app: *App) bool {
    return app.doc_controller.opencommand.len > 0;
}
