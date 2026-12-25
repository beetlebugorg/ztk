//! The `ztk::document` command: the state of a document that the app
//! opens and saves (ztk#2345).
//!
//!     ztk::document create NAME ?-option value ...?   ;# makes the command NAME
//!     NAME new | open ?PATH? | save | saveas | close  ;# 1 when done, 0 on a cancel
//!     NAME modified ?BOOLEAN?
//!     NAME change done|undone|redone|cleared
//!     NAME revert
//!     NAME path
//!     NAME cget -option | configure ?-option? ?value ...?
//!     NAME destroy
//!
//! A document is a record on the App: the path, the modified flag, and
//! the options. The app does the I/O: `-read CMD` gets the path of the
//! file to read, and `-write CMD` the path to write, so a binary format
//! works too. Each command option is a command prefix: ztk appends the
//! path for `-read` and `-write`, and no word for `-new` and `-changed`,
//! and runs it at the global level.
//!
//! The flow of each action:
//!
//! - `new`, `open`, and `close` of a modified document ask "Save the
//!   changes to NAME?" with `tk_messageBox -type yesnocancel`. Yes runs
//!   `save`, no goes on, and cancel (or a save that ends with a cancel)
//!   gives 0 and changes nothing.
//! - `new` runs `-new`, then the document is untitled and not modified.
//! - `open` with no path asks with `tk_getOpenFile`; an empty answer gives
//!   0. It runs `-read PATH`, then the path is PATH and the document is
//!   not modified.
//! - `save` with no path is `saveas`. `saveas` asks with `tk_getSaveFile`.
//!   Each runs `-write PATH`, then the path is PATH and the document is
//!   not modified.
//! - `close` changes no state: it gives 1 when the document can go.
//! - `revert` reads the file again, after the question "Revert to the
//!   saved version?" when the document is modified.
//!
//! A save is atomic when the interp has the capability file: `-write`
//! gets the path of a new file in the folder of the file, and when it
//! returns, ztk gives the new file the permissions of the old one and
//! renames it over the old one. An error of `-write` deletes the new
//! file, so the old file stays as it was.
//!
//! The watch of the file: a document with a path and the file capability
//! takes the stamp of its file (`file stat`: mtime, size, inode) at each
//! open, save, and revert, and watches the folder with `ztcl::watch`
//! (inotify, FSEvents, ReadDirectoryChangesW). A weak timer of the loop
//! reads the changes each second; where `ztcl::watch` has no folders
//! (the web, the phones), it compares the stamp every two seconds. A
//! change of the stamp is a change by another program: an own save
//! renews the stamp first, so its events change nothing. A new stamp
//! sends `<<DocumentChanged>>` to the window, and a missing file sends
//! `<<DocumentDeleted>>`. With no binding of the event on a tag of the
//! window, ztk asks to reload a changed file; no, and a deleted file,
//! mark the document as modified.
//!
//! Autosave (`-autosave SECONDS`): the first change after a write arms a
//! weak timer of the loop. When it fires and the document is still
//! modified, `-write` writes a recovery file in the data folder of the
//! app (recovery.zig). A save point and a clean close delete the
//! recovery files, so those that stay are the files of a run that
//! crashed: `ztk::documents recover` lists them and opens one as a
//! modified document with the path of the file (`recoverFrom`).
//!
//! Types (`-type`): a document with a type passes it to `-read` and
//! `-write` after the path, and `open` and `saveas` set it from the
//! extension of the file, with the `-types` of `ztk::documents`.
//! `export` runs `-write PATH TYPE` and changes no state.
//!
//! An error of `-read`, `-write`, or `-new` leaves the state and is the
//! error of the action. A save and an open add the file to the recent
//! documents of the system (recent.zig) when the platform has the list
//! and the file commands give host paths; otherwise they skip it.
//!
//! The title of `-window` is "NAME - APP", or "Untitled - APP", or the
//! name alone with no `-app`. A modified document gets the mark of the
//! platform: `wm attributes W -modified 1` on aqua, a leading "*"
//! elsewhere. The close button of the window (`WM_DELETE_WINDOW`) runs
//! `close`, and destroys the window when `close` gives 1. Each change of
//! the modified flag or of the path runs `-changed`.
//!
//! The change count (ztk#2346, land 4), as `updateChangeCount:` of
//! NSDocument: `change done` and `redone` add one, `undone` takes one
//! away, and `cleared` makes a save point. A save, an open, and a new
//! make a save point too. The document is modified when the count is not
//! the count of the save point, so an undo back to the save clears the
//! mark. A change after an undo past the save point makes the save point
//! unreachable. `modified 1` makes it unreachable too, and `modified 0`
//! makes a save point.
//!
//! `-history WIDGET` follows the undo stack of a text widget or a canvas
//! (`CANVAS history`) with no script: the widget has a position, the id
//! of its last done step (undo.zig of the text, history.zig of the
//! canvas), and the document is also modified when the position is not
//! the one of its save point. Each change of the history tells the App,
//! and the documents of the widget look again at the next idle time.
//!
//! The record and its strings are in the allocator of the App. The
//! command NAME holds the record; a delete of the command (`destroy` or
//! `rename NAME {}`) frees it, or marks it while an action of it waits in
//! a dialog, and the action frees it when it returns.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const options = @import("options.zig");
const documents = @import("documents.zig");
const recovery = @import("recovery.zig");
const Value = ztcl.Value;

pub const Document = struct {
    app: *App,
    name: []u8,
    window: []u8,
    app_name: []u8,
    filetypes: []u8,
    defaultextension: []u8,
    initialdir: []u8,
    read: []u8,
    write: []u8,
    new: []u8,
    changed: []u8,
    /// `-read`, `-write`, `-new`, and `-changed` when each is a command
    /// value of ztcl (ztcl#2395), held: its text alone does not name the
    /// command (ztk#2247).
    read_held: ?Value = null,
    write_held: ?Value = null,
    new_held: ?Value = null,
    changed_held: ?Value = null,
    path: []u8,
    history: []u8,
    autosave: []u8,
    /// The name of the document type (`-type`), or empty. A document
    /// with a type passes it to `-read` and `-write` after the path, and
    /// `open` and `saveas` set it from the extension of the file.
    doc_type: []u8,
    /// The timer of the next autosave, or null.
    autosave_timer: ?u64 = null,
    /// The base name and the data file of the recovery files, or empty.
    rec_base: []u8 = &.{},
    rec_data: []u8 = &.{},
    /// The watch of the file: the timer, the handle of `ztcl::watch` or
    /// empty, and the stamp of the file at the last open or save, or
    /// empty for no file.
    watch_timer: ?u64 = null,
    watcher: []u8 = &.{},
    stamp: []u8 = &.{},
    /// The time of the loop clock of the last stamp, in microseconds.
    stamped_at: i64 = 0,
    modified: bool = false,
    /// The change count and its count at the save point; null when the
    /// save point cannot come back.
    count: i64 = 0,
    saved_count: ?i64 = 0,
    /// The position of the history widget at the save point, or null.
    saved_pos: ?u64 = null,
    /// The count of the actions of the document that run now.
    busy: u32 = 0,
    /// True after a delete of the command while an action runs.
    dead: bool = false,

    fn free(d: *Document) void {
        const gpa = d.app.gpa;
        if (d.autosave_timer) |id| _ = d.app.loop.cancel(id);
        dropRecovery(d);
        // The interp closes its watches when it ends.
        stopWatch(d, null);
        inline for (string_fields) |f| gpa.free(@field(d, f));
        inline for (.{ d.read_held, d.write_held, d.new_held, d.changed_held }) |h| if (h) |v| d.app.it.release(v);
        gpa.free(d.name);
        gpa.free(d.path);
        gpa.destroy(d);
    }
};

/// The options and their fields, in the order of `configure`.
const option_names = [_][]const u8{ "-window", "-app", "-filetypes", "-defaultextension", "-initialdir", "-read", "-write", "-new", "-changed", "-history", "-autosave", "-type" };
const string_fields = [_][]const u8{ "window", "app_name", "filetypes", "defaultextension", "initialdir", "read", "write", "new", "changed", "history", "autosave", "doc_type" };

pub const State = struct {
    list: std.ArrayListUnmanaged(*Document) = .empty,
    /// The idle call that looks at the histories again.
    sync_idle: ?u64 = null,

    pub fn deinit(s: *State, app: *App) void {
        if (s.sync_idle) |id| _ = app.loop.cancel(id);
        s.sync_idle = null;
        for (s.list.items) |d| {
            if (app.it.findCommand(d.name)) |c| if (c.ctx == @as(?*anyopaque, d)) {
                c.ctx = null;
                c.on_delete = null;
            };
            // An action that waits in a dialog frees its record when it
            // returns.
            if (d.busy == 0) d.free() else d.dead = true;
        }
        s.list.deinit(app.gpa);
    }

    fn remove(s: *State, d: *Document) void {
        for (s.list.items, 0..) |x, i| if (x == d) {
            _ = s.list.orderedRemove(i);
            return;
        };
    }
};

pub fn register(it: *ztcl.Interp) !void {
    try it.register("ztk::document", cmdDocument);
    try it.register("::ztk::priv::document_close", cmdClose);
}

pub fn cmdDocument(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs("ztk::document create name ?-option value ...?");
    const sub = try it.str(argv[1]);
    if (!std.mem.eql(u8, sub, "create")) return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be create", .{sub});
    if (argv.len < 3 or argv.len % 2 == 0) return it.wrongArgs("ztk::document create name ?-option value ...?");
    const name = try it.str(argv[2]);
    if (name.len == 0) return it.fail("a document needs a name", .{});
    if (it.findCommand(name) != null) return it.fail("command \"{s}\" already exists", .{name});
    const gpa = app.gpa;
    const d = try gpa.create(Document);
    d.* = .{ .app = app, .name = &.{}, .window = &.{}, .app_name = &.{}, .filetypes = &.{}, .defaultextension = &.{}, .initialdir = &.{}, .read = &.{}, .write = &.{}, .new = &.{}, .changed = &.{}, .path = &.{}, .history = &.{}, .autosave = &.{}, .doc_type = &.{} };
    errdefer d.free();
    d.name = try gpa.dupe(u8, name);
    d.window = try gpa.dupe(u8, ".");
    d.autosave = try gpa.dupe(u8, "0");
    try configure(d, it, argv[3..]);
    try app.documents.list.append(gpa, d);
    // `attach` runs `wm`, which a script can replace: it can make other
    // documents, also one of this name.
    errdefer app.documents.remove(d);
    // An error after `wm protocol` gives the close button back.
    errdefer detach(d, it);
    try attach(d, it);
    if (it.findCommand(name) != null) return it.fail("command \"{s}\" already exists", .{name});
    // The name of the command is in the memory of the interpreter, as the
    // name of a widget command (widget.zig).
    try it.register(try it.alloc().dupe(u8, name), documentCommand);
    const c = it.findCommand(name).?;
    c.ctx = d;
    c.on_delete = commandGone;
    return .{ .str = try it.alloc().dupe(u8, name) };
}

fn commandGone(_: *ztcl.Interp, c: *ztcl.interp.Command) void {
    const d: *Document = @ptrCast(@alignCast(c.ctx orelse return));
    if (c.imported) return;
    c.ctx = null;
    d.app.documents.remove(d);
    detach(d, d.app.it);
    stopWatch(d, d.app.it);
    if (d.busy == 0) d.free() else d.dead = true;
}

pub fn find(it: *ztcl.Interp, name: []const u8) ?*Document {
    const c = it.findCommand(name) orelse return null;
    if (c.impl != .native or c.impl.native != documentCommand) return null;
    const d: *Document = @ptrCast(@alignCast(c.ctx orelse return null));
    return if (d.dead) null else d;
}

const usage = "new|open|save|saveas|export|close|revert|modified|change|path|cget|configure|destroy ?arg ...?";

fn documentCommand(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const name = try it.str(argv[0]);
    const d = find(it, name) orelse return it.fail("invalid command name \"{s}\"", .{name});
    if (argv.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} " ++ usage ++ "\"", .{name});
    const sub = try it.str(argv[1]);
    d.busy += 1;
    defer {
        d.busy -= 1;
        if (d.dead and d.busy == 0) d.free();
    }
    const eq = std.mem.eql;
    if (eq(u8, sub, "new") or eq(u8, sub, "save") or eq(u8, sub, "saveas") or eq(u8, sub, "close")) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s}\"", .{ name, sub });
        const done = if (eq(u8, sub, "new"))
            try actNew(d, it)
        else if (eq(u8, sub, "save"))
            try save(d, it)
        else if (eq(u8, sub, "saveas"))
            try saveAs(d, it)
        else
            try askSave(d, it);
        return .{ .int = @intFromBool(done) };
    }
    if (eq(u8, sub, "export")) {
        if (argv.len > 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} export ?type? ?path?\"", .{name});
        const ty = if (argv.len >= 3) try it.alloc().dupe(u8, try it.str(argv[2])) else "";
        const path = if (argv.len == 4) try it.alloc().dupe(u8, try it.str(argv[3])) else "";
        return .{ .int = @intFromBool(try exportTo(d, it, ty, path)) };
    }
    if (eq(u8, sub, "revert")) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} revert\"", .{name});
        return .{ .int = @intFromBool(try revert(d, it)) };
    }
    if (eq(u8, sub, "open")) {
        if (argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} open ?path?\"", .{name});
        const path = if (argv.len == 3) try it.str(argv[2]) else "";
        return .{ .int = @intFromBool(try open(d, it, path)) };
    }
    if (eq(u8, sub, "modified")) {
        if (argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} modified ?boolean?\"", .{name});
        if (argv.len == 3) {
            const text = try it.str(argv[2]);
            const b = options.parseBool(text) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{text});
            if (b) {
                d.saved_count = null;
            } else savePoint(d);
            try refresh(d, it);
        }
        return .{ .int = @intFromBool(d.modified) };
    }
    if (eq(u8, sub, "change")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} change done|undone|redone|cleared\"", .{name});
        const kind = try it.str(argv[2]);
        if (eq(u8, kind, "done") or eq(u8, kind, "redone")) {
            // A new change after an undo past the save point: the redo
            // steps that led to the save are gone.
            if (eq(u8, kind, "done")) if (d.saved_count) |s| if (s > d.count) {
                d.saved_count = null;
            };
            d.count += 1;
        } else if (eq(u8, kind, "undone")) {
            d.count -= 1;
        } else if (eq(u8, kind, "cleared")) {
            savePoint(d);
        } else return it.fail("bad change \"{s}\": must be done, undone, redone, or cleared", .{kind});
        try refresh(d, it);
        return .{ .int = @intFromBool(d.modified) };
    }
    if (eq(u8, sub, "path")) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} path\"", .{name});
        return .{ .str = try it.alloc().dupe(u8, d.path) };
    }
    if (eq(u8, sub, "cget")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} cget option\"", .{name});
        return .{ .str = try it.alloc().dupe(u8, (try field(d, it, try it.str(argv[2]))).*) };
    }
    if (eq(u8, sub, "configure")) {
        if (argv.len == 2) {
            var out: [option_names.len * 2]Value = undefined;
            inline for (option_names, string_fields, 0..) |o, f, i| {
                out[2 * i] = .{ .str = o };
                out[2 * i + 1] = .{ .str = try it.alloc().dupe(u8, @field(d, f)) };
            }
            return try ztcl.value.newList(it.alloc(), &out);
        }
        if (argv.len == 3) {
            const p = try field(d, it, try it.str(argv[2]));
            if (heldSlot(d, p)) |slot| if (slot.*) |v| return v;
            return .{ .str = try it.alloc().dupe(u8, p.*) };
        }
        if (argv.len % 2 != 0) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{try it.str(argv[argv.len - 1])});
        detach(d, it);
        const r = configure(d, it, argv[2..]);
        try attach(d, it);
        try r;
        return .{ .str = "" };
    }
    if (eq(u8, sub, "destroy")) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} destroy\"", .{name});
        _ = try it.callWords(&.{ .{ .str = "rename" }, .{ .str = name }, .{ .str = "" } });
        return .{ .str = "" };
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be change, close, cget, configure, destroy, export, modified, new, open, path, revert, save, or saveas", .{sub});
}

/// The position of the history widget of `d`, or null with none.
fn historyPos(d: *const Document) ?u64 {
    if (d.history.len == 0) return null;
    const w = d.app.widgets.get(d.history) orelse return null;
    if (w.class == &@import("widgets/text.zig").class) return @import("widgets/text.zig").historyPosition(w);
    if (w.class == &@import("canvas/canvas.zig").class) return @import("canvas/history.zig").position(w);
    return null;
}

/// Makes the state now the save point.
fn savePoint(d: *Document) void {
    d.saved_count = d.count;
    d.saved_pos = historyPos(d);
    dropRecovery(d);
}

/// The modified state from the count and the history.
fn isModified(d: *const Document) bool {
    const sc = d.saved_count orelse return true;
    if (sc != d.count) return true;
    const pos = historyPos(d) orelse return false;
    const sp = d.saved_pos orelse return true;
    return pos != sp;
}

/// Sets the modified state from the count and the history, and shows a change.
fn refresh(d: *Document, it: *ztcl.Interp) ztcl.Error!void {
    const m = isModified(d);
    if (m) armAutosave(d);
    if (m == d.modified) return;
    d.modified = m;
    try changed(d, it);
}

/// A change of the history of the widget `w`: the documents that follow
/// it look again at the next idle time, out of the command of the widget.
pub fn historyChanged(app: *App, w: anytype) void {
    const s = &app.documents;
    if (s.sync_idle != null) return;
    for (s.list.items) |d| if (!d.dead and std.mem.eql(u8, d.history, w.path)) {
        s.sync_idle = app.loop.addNativeIdle(syncIdle, app) catch null;
        return;
    };
}

fn syncIdle(ctx: ?*anyopaque) void {
    const app: *App = @ptrCast(@alignCast(ctx.?));
    app.documents.sync_idle = null;
    // A script of -changed can make or delete documents: a copy of the list.
    const list = app.gpa.dupe(*Document, app.documents.list.items) catch return;
    defer app.gpa.free(list);
    for (list) |d| d.busy += 1;
    for (list) |d| {
        if (!d.dead and d.history.len > 0) refresh(d, app.it) catch {};
    }
    for (list) |d| {
        d.busy -= 1;
        if (d.dead and d.busy == 0) d.free();
    }
}

fn field(d: *Document, it: *ztcl.Interp, opt: []const u8) ztcl.Error!*[]u8 {
    inline for (option_names, string_fields) |o, f| if (std.mem.eql(u8, opt, o)) return &@field(d, f);
    return it.fail("unknown option \"{s}\"", .{opt});
}

/// Sets the option pairs of `args`. Each value is checked before the
/// first change, so a bad pair changes nothing.
fn configure(d: *Document, it: *ztcl.Interp, args: []const Value) ztcl.Error!void {
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const p = try field(d, it, try it.str(args[i]));
        if (p == &d.window) try checkWindow(it, try it.str(args[i + 1]));
        if (p == &d.history) try checkHistory(d.app, it, try it.str(args[i + 1]));
        if (p == &d.autosave) _ = try parseSeconds(it, try it.str(args[i + 1]));
    }
    i = 0;
    while (i < args.len) : (i += 2) {
        const p = try field(d, it, try it.str(args[i]));
        const v = try d.app.gpa.dupe(u8, try it.str(args[i + 1]));
        d.app.gpa.free(p.*);
        p.* = v;
        if (heldSlot(d, p)) |slot| {
            const held: ?Value = if (it.holdsCommandValue(args[i + 1])) args[i + 1] else null;
            if (held) |x| try it.hold(x);
            if (slot.*) |x| it.release(x);
            slot.* = held;
        }
        // The state of the new widget is the state of the document: its
        // position is the save point when the document is not modified.
        if (p == &d.history) d.saved_pos = if (d.modified) null else historyPos(d);
        if (p == &d.autosave) {
            if (d.autosave_timer) |id| _ = d.app.loop.cancel(id);
            d.autosave_timer = null;
            if (d.modified) armAutosave(d);
        }
    }
}

fn parseSeconds(it: *ztcl.Interp, text: []const u8) ztcl.Error!u32 {
    return std.fmt.parseInt(u32, std.mem.trim(u8, text, " \t"), 10) catch
        it.fail("bad autosave \"{s}\": must be a count of seconds", .{text});
}

// ---- Autosave and recovery ----

fn autosaveSeconds(d: *const Document) u32 {
    return std.fmt.parseInt(u32, std.mem.trim(u8, d.autosave, " \t"), 10) catch 0;
}

/// Starts the timer of the next autosave, when none runs.
fn armAutosave(d: *Document) void {
    const secs = autosaveSeconds(d);
    if (secs == 0 or d.autosave_timer != null or d.write.len == 0 or d.dead) return;
    d.autosave_timer = d.app.loop.addNativeWeak(@as(i64, secs) * std.time.us_per_s, autosaveFire, d) catch null;
}

fn autosaveFire(ctx: ?*anyopaque) void {
    const d: *Document = @ptrCast(@alignCast(ctx.?));
    d.autosave_timer = null;
    if (d.dead or !d.modified) return;
    // An action waits in a dialog: try again later.
    if (d.busy > 0) return armAutosave(d);
    d.busy += 1;
    defer {
        d.busy -= 1;
        if (d.dead and d.busy == 0) d.free();
    }
    writeRecovery(d, d.app.it) catch |e| d.app.backgroundError(e);
}

/// True when the interp writes host files, so a recovery file can be made.
fn canRecover(app: *App, it: *ztcl.Interp) bool {
    if (it.capabilities & @backingInt(ztcl.interp.Capability.file) == 0 or !it.fs.host) return false;
    return app.io != null and documents.dataDir(app).len > 0;
}

/// Writes the recovery files of `d` with `-write`.
fn writeRecovery(d: *Document, it: *ztcl.Interp) ztcl.Error!void {
    const app = d.app;
    if (!canRecover(app, it)) return;
    const io = app.io.?;
    const dir = documents.dataDir(app);
    const gpa = app.gpa;
    if (d.rec_base.len == 0) {
        var taken: std.ArrayListUnmanaged([]const u8) = .empty;
        for (app.documents.list.items) |x| if (x.rec_base.len > 0) try taken.append(it.alloc(), x.rec_base);
        const base = recovery.newBase(gpa, io, dir, taken.items) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return it.fail("cannot make the folder of the recovery files in \"{s}\"", .{dir}),
        };
        errdefer gpa.free(base);
        const ext = if (d.path.len > 0) std.fs.path.extension(d.path) else d.defaultextension;
        d.rec_data = try recovery.dataName(gpa, base, ext);
        d.rec_base = base;
    }
    const full = try recovery.filePath(it.alloc(), dir, d.rec_data);
    try atomicWrite(d, it, full, d.doc_type);
    if (d.dead) return;
    recovery.writeInfo(gpa, io, dir, d.rec_base, d.rec_data, d.path) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return it.fail("cannot write the recovery file of \"{s}\"", .{d.name}),
    };
}

/// Deletes the recovery files of `d`.
fn dropRecovery(d: *Document) void {
    if (d.rec_base.len == 0) return;
    const app = d.app;
    if (app.io) |io| {
        const dir = documents.dataDir(app);
        if (dir.len > 0) recovery.delete(app.gpa, io, dir, d.rec_base, d.rec_data);
    }
    app.gpa.free(d.rec_base);
    app.gpa.free(d.rec_data);
    d.rec_base = &.{};
    d.rec_data = &.{};
}

/// The base names of the recovery files of the documents of this run.
pub fn recoveryBases(app: *App, a: std.mem.Allocator) ![]const []const u8 {
    var out: std.ArrayListUnmanaged([]const u8) = .empty;
    for (app.documents.list.items) |x| if (x.rec_base.len > 0) try out.append(a, x.rec_base);
    return out.items;
}

/// Reads the recovery file `data_path` into `d`, which then has the path
/// `path`, owns the recovery files, and is modified.
pub fn recoverFrom(d: *Document, it: *ztcl.Interp, data_path: []const u8, path: []const u8, base: []const u8, data: []const u8) ztcl.Error!void {
    if (d.read.len == 0) return it.fail("document \"{s}\" has no -read", .{d.name});
    d.busy += 1;
    defer {
        d.busy -= 1;
        if (d.dead and d.busy == 0) d.free();
    }
    _ = try callPrefix(it, d.read, d.read_held, try fileArgs(it, data_path, d.doc_type));
    if (d.dead) return it.fail("document \"{s}\" was deleted", .{d.name});
    const gpa = d.app.gpa;
    const p = try gpa.dupe(u8, path);
    gpa.free(d.path);
    d.path = p;
    dropRecovery(d);
    d.rec_base = try gpa.dupe(u8, base);
    d.rec_data = try gpa.dupe(u8, data);
    d.saved_count = null;
    d.modified = true;
    armAutosave(d);
    startWatch(d, it, true);
    try changed(d, it);
}

/// An error unless `path` is empty, a text widget, or a canvas.
fn checkHistory(app: *App, it: *ztcl.Interp, path: []const u8) ztcl.Error!void {
    if (path.len == 0) return;
    const w = app.widgets.get(path) orelse return options.badWindow(it, path);
    if (w.class != &@import("widgets/text.zig").class and w.class != &@import("canvas/canvas.zig").class)
        return it.fail("bad history \"{s}\": must be a text or a canvas", .{path});
}

/// An error unless `path` is empty or a toplevel.
fn checkWindow(it: *ztcl.Interp, path: []const u8) ztcl.Error!void {
    if (path.len == 0) return;
    const top = it.callWords(&.{ .{ .str = "winfo" }, .{ .str = "toplevel" }, .{ .str = path } }) catch
        return it.fail("bad window \"{s}\": must be a toplevel", .{path});
    if (!std.mem.eql(u8, try it.str(top), path)) return it.fail("bad window \"{s}\": must be a toplevel", .{path});
}

/// The window of the document, when it exists.
pub fn window(d: *Document) ?[]const u8 {
    if (d.window.len == 0) return null;
    if (d.app.widgets.get(d.window) == null) return null;
    return d.window;
}

/// The name that the title and the question show.
fn shownName(d: *const Document) []const u8 {
    if (d.path.len == 0) return "Untitled";
    const p = std.mem.trimEnd(u8, d.path, "/\\");
    const cut = std.mem.lastIndexOfAny(u8, p, "/\\") orelse return p;
    return p[cut + 1 ..];
}

/// Calls the command prefix `prefix` with the words `extra` at the
/// global level.
/// The words after `-read` and `-write`: the path, and the type when the
/// document has one.
fn fileArgs(it: *ztcl.Interp, path: []const u8, ty: []const u8) ztcl.Error![]const Value {
    const a = it.alloc();
    if (ty.len == 0) return a.dupe(Value, &.{.{ .str = try a.dupe(u8, path) }});
    return a.dupe(Value, &.{ .{ .str = try a.dupe(u8, path) }, .{ .str = try a.dupe(u8, ty) } });
}

/// Sets the type of a document, as `configure -type`.
pub fn setType(d: *Document, name: []const u8) error{OutOfMemory}!void {
    const n = try d.app.gpa.dupe(u8, name);
    d.app.gpa.free(d.doc_type);
    d.doc_type = n;
}

/// The held value of the command field `p`, or null for another field.
fn heldSlot(d: *Document, p: *[]u8) ?*?Value {
    if (p == &d.read) return &d.read_held;
    if (p == &d.write) return &d.write_held;
    if (p == &d.new) return &d.new_held;
    if (p == &d.changed) return &d.changed_held;
    return null;
}

fn callPrefix(it: *ztcl.Interp, prefix: []const u8, held: ?Value, extra: []const Value) ztcl.Error!Value {
    // A command value is the first word as it is (ztk#2247).
    const words = if (held) |hv| &[_]Value{hv} else try it.list(.{ .str = prefix });
    const all = try it.alloc().alloc(Value, words.len + extra.len);
    @memcpy(all[0..words.len], words);
    @memcpy(all[words.len..], extra);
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

fn isAqua(it: *ztcl.Interp) bool {
    const v = it.eval("tk windowingsystem") catch return false;
    return std.mem.eql(u8, it.str(v) catch return false, "aqua");
}

/// Sets the title and the modified mark of the window.
fn showState(d: *Document, it: *ztcl.Interp) ztcl.Error!void {
    const w = window(d) orelse return;
    const a = it.alloc();
    const aqua = isAqua(it);
    const mark = if (d.modified and !aqua) "*" else "";
    const title = if (d.app_name.len > 0)
        try std.fmt.allocPrint(a, "{s}{s} - {s}", .{ mark, shownName(d), d.app_name })
    else
        try std.fmt.allocPrint(a, "{s}{s}", .{ mark, shownName(d) });
    _ = try it.callWords(&.{ .{ .str = "wm" }, .{ .str = "title" }, .{ .str = w }, .{ .str = title } });
    if (aqua) _ = try it.callWords(&.{ .{ .str = "wm" }, .{ .str = "attributes" }, .{ .str = w }, .{ .str = "-modified" }, .{ .int = @intFromBool(d.modified) } });
}

/// Shows the state on the window and makes its close button ask.
fn attach(d: *Document, it: *ztcl.Interp) ztcl.Error!void {
    const w = window(d) orelse return;
    try showState(d, it);
    const script = try ztcl.value.newList(it.alloc(), &.{ .{ .str = "::ztk::priv::document_close" }, .{ .str = d.name } });
    _ = try it.callWords(&.{ .{ .str = "wm" }, .{ .str = "protocol" }, .{ .str = w }, .{ .str = "WM_DELETE_WINDOW" }, script });
}

/// Gives the close button of the window back to Tk, when it is ours.
fn detach(d: *Document, it: *ztcl.Interp) void {
    const w = window(d) orelse return;
    const cur = it.callWords(&.{ .{ .str = "wm" }, .{ .str = "protocol" }, .{ .str = w }, .{ .str = "WM_DELETE_WINDOW" } }) catch return;
    const words = it.list(cur) catch return;
    if (words.len != 2) return;
    if (!std.mem.eql(u8, it.str(words[0]) catch return, "::ztk::priv::document_close")) return;
    if (!std.mem.eql(u8, it.str(words[1]) catch return, d.name)) return;
    _ = it.callWords(&.{ .{ .str = "wm" }, .{ .str = "protocol" }, .{ .str = w }, .{ .str = "WM_DELETE_WINDOW" }, .{ .str = "" } }) catch {};
}

/// Shows the new state, and runs `-changed`.
fn changed(d: *Document, it: *ztcl.Interp) ztcl.Error!void {
    try showState(d, it);
    if (d.changed.len > 0 and !d.dead) _ = try callPrefix(it, d.changed, d.changed_held, &.{});
}

/// Sets the path and clears the modified flag after a read or a write.
fn settle(d: *Document, it: *ztcl.Interp, path: []const u8) ztcl.Error!void {
    const was_modified = d.modified;
    const same = std.mem.eql(u8, path, d.path);
    if (!same) {
        const p = try d.app.gpa.dupe(u8, path);
        d.app.gpa.free(d.path);
        d.path = p;
    }
    d.modified = false;
    savePoint(d);
    if (path.len > 0) addRecent(d.app, it, path);
    startWatch(d, it, !same);
    if (!same or was_modified) try changed(d, it);
}

// ---- The watch of the file ----

/// The time of the last write of the file of `d` in nanoseconds, where the
/// file commands give host paths and the file system keeps the part below
/// the second. Else null.
fn exactTime(d: *Document, it: *ztcl.Interp) ?i96 {
    if (comptime !ztcl.fsroot.supported) return null;
    const io = d.app.io orelse return null;
    if (!it.fs.host) return null;
    const saved = it.result;
    defer it.result = saved;
    const full = ztcl.fsroot.need(it, d.path) catch return null;
    const st = std.Io.Dir.cwd().statFile(io, full, .{}) catch return null;
    const ns: i96 = st.mtime.nanoseconds;
    return if (@mod(ns, std.time.ns_per_s) == 0) null else ns;
}

/// The stamp of the file of `d`, or an empty string with no file.
fn fileStamp(d: *Document, it: *ztcl.Interp) []const u8 {
    if (d.path.len == 0) return "";
    const a = it.alloc();
    const saved = it.result;
    defer it.result = saved;
    _ = it.callWords(&.{ .{ .str = "file" }, .{ .str = "stat" }, .{ .str = d.path }, .{ .str = "::ztk::priv::document_stat" } }) catch return "";
    defer _ = it.eval("unset -nocomplain ::ztk::priv::document_stat") catch {};
    const s = it.eval("concat $::ztk::priv::document_stat(mtime) $::ztk::priv::document_stat(size) $::ztk::priv::document_stat(ino)") catch return "";
    const text = it.str(s) catch return "";
    if (exactTime(d, it)) |ns| return std.fmt.allocPrint(a, "{s} {d}", .{ text, ns }) catch "";
    return a.dupe(u8, text) catch "";
}

fn canWatch(it: *ztcl.Interp) bool {
    return it.capabilities & @backingInt(ztcl.interp.Capability.file) != 0;
}

/// Takes the stamp of the file, and watches its folder. `moved`: the
/// path changed, so the watch of the old folder goes.
fn startWatch(d: *Document, it: *ztcl.Interp, moved: bool) void {
    if (moved) stopWatch(d, it);
    if (d.path.len == 0 or !canWatch(it) or d.dead) return;
    const gpa = d.app.gpa;
    const st = gpa.dupe(u8, fileStamp(d, it)) catch return;
    gpa.free(d.stamp);
    d.stamp = st;
    d.stamped_at = d.app.loop.clock.now(d.app.loop.clock.ctx);
    if (d.watcher.len > 0) {
        // The events of an own save are in the queue now: drop them.
        _ = watchSaysChanged(d, it) catch {};
    } else watch: {
        const saved = it.result;
        defer it.result = saved;
        const dir = it.callWords(&.{ .{ .str = "file" }, .{ .str = "dirname" }, .{ .str = d.path } }) catch break :watch;
        const h = it.callWords(&.{ .{ .str = "ztcl::watch" }, .{ .str = "add" }, dir }) catch break :watch;
        d.watcher = gpa.dupe(u8, it.str(h) catch break :watch) catch break :watch;
    }
    armWatch(d);
}

fn armWatch(d: *Document) void {
    if (d.watch_timer != null or d.path.len == 0 or d.dead) return;
    const ms: i64 = if (d.watcher.len > 0) 1000 else 2000;
    d.watch_timer = d.app.loop.addNativeWeak(ms * std.time.us_per_ms, watchFire, d) catch null;
}

/// Stops the watch. With no interp, the handle stays for the interp to close.
fn stopWatch(d: *Document, it: ?*ztcl.Interp) void {
    if (d.watch_timer) |id| _ = d.app.loop.cancel(id);
    d.watch_timer = null;
    const gpa = d.app.gpa;
    if (d.watcher.len > 0) {
        if (it) |i| {
            const saved = i.result;
            _ = i.callWords(&.{ .{ .str = "ztcl::watch" }, .{ .str = "remove" }, .{ .str = d.watcher } }) catch {};
            i.result = saved;
        }
        gpa.free(d.watcher);
        d.watcher = &.{};
    }
    gpa.free(d.stamp);
    d.stamp = &.{};
}

fn watchFire(ctx: ?*anyopaque) void {
    const d: *Document = @ptrCast(@alignCast(ctx.?));
    d.watch_timer = null;
    if (d.dead) return;
    // An action runs, or waits in a dialog: look again later.
    if (d.busy > 0) return armWatch(d);
    d.busy += 1;
    defer {
        d.busy -= 1;
        if (d.dead and d.busy == 0) d.free() else armWatch(d);
    }
    checkFile(d, d.app.it) catch |e| d.app.backgroundError(e);
}

/// True when the changes of the watcher name the file of `d`.
fn watchSaysChanged(d: *Document, it: *ztcl.Interp) ztcl.Error!bool {
    const saved = it.result;
    defer it.result = saved;
    const v = it.callWords(&.{ .{ .str = "ztcl::watch" }, .{ .str = "changes" }, .{ .str = d.watcher } }) catch return true;
    const tail = std.fs.path.basename(d.path);
    var hit = false;
    for (try it.list(v)) |pair| {
        const kv = try it.list(pair);
        if (kv.len != 2) continue;
        const kind = try it.str(kv[0]);
        const p = try it.str(kv[1]);
        if (std.mem.eql(u8, kind, "overflow") or std.mem.eql(u8, std.fs.path.basename(p), tail)) hit = true;
    }
    return hit;
}

/// Looks at the file, and tells of a change by another program.
fn checkFile(d: *Document, it: *ztcl.Interp) ztcl.Error!void {
    if (d.path.len == 0) return;
    const event = d.watcher.len > 0;
    if (event and !try watchSaysChanged(d, it)) return;
    const now = fileStamp(d, it);
    if (std.mem.eql(u8, now, d.stamp)) {
        // With the time in nanoseconds, an equal stamp is the same file:
        // the event is a late one of an own save, or of new permissions.
        if (!event or now.len == 0 or exactTime(d, it) != null) return;
        // A stamp of whole seconds: a write of the same size in the
        // second of the stamp keeps it. An event says a change, unless it
        // can be a late event of an own save (FSEvents has a latency).
        const age = d.app.loop.clock.now(d.app.loop.clock.ctx) - d.stamped_at;
        if (age < 3 * std.time.us_per_s) return;
    }
    const gpa = d.app.gpa;
    const st = try gpa.dupe(u8, now);
    gpa.free(d.stamp);
    d.stamp = st;
    try fileChanged(d, it, now.len == 0);
}

/// True when a tag of the window `w` has a binding of `event`.
fn hasBinding(it: *ztcl.Interp, w: []const u8, event: []const u8) bool {
    const saved = it.result;
    defer it.result = saved;
    const tags = it.callWords(&.{ .{ .str = "bindtags" }, .{ .str = w } }) catch return false;
    for (it.list(tags) catch return false) |tag| {
        const b = it.callWords(&.{ .{ .str = "bind" }, tag, .{ .str = event } }) catch continue;
        const text: []const u8 = it.str(b) catch "";
        if (text.len > 0) return true;
    }
    return false;
}

/// The file changed (or went, with `deleted`): the event, or the question.
fn fileChanged(d: *Document, it: *ztcl.Interp, deleted: bool) ztcl.Error!void {
    const event = if (deleted) "<<DocumentDeleted>>" else "<<DocumentChanged>>";
    if (window(d)) |w| if (hasBinding(it, w, event)) {
        const path = try it.alloc().dupe(u8, d.path);
        _ = try it.callWords(&.{ .{ .str = "event" }, .{ .str = "generate" }, .{ .str = try it.alloc().dupe(u8, w) }, .{ .str = event }, .{ .str = "-data" }, .{ .str = path } });
        return;
    };
    if (!deleted) {
        const a = it.alloc();
        var words: std.ArrayListUnmanaged(Value) = .empty;
        const msg = if (d.modified)
            try std.fmt.allocPrint(a, "The file {s} changed on disk. Reload it? The changes in this window are lost.", .{shownName(d)})
        else
            try std.fmt.allocPrint(a, "The file {s} changed on disk. Reload it?", .{shownName(d)});
        try words.appendSlice(a, &.{ .{ .str = "tk_messageBox" }, .{ .str = "-type" }, .{ .str = "yesno" }, .{ .str = "-icon" }, .{ .str = "question" }, .{ .str = "-message" }, .{ .str = msg } });
        if (d.app_name.len > 0) try words.appendSlice(a, &.{ .{ .str = "-title" }, .{ .str = try a.dupe(u8, d.app_name) } });
        if (window(d)) |w| try words.appendSlice(a, &.{ .{ .str = "-parent" }, .{ .str = try a.dupe(u8, w) } });
        const r = try it.str(try it.callWords(words.items));
        if (d.dead) return;
        if (std.mem.eql(u8, r, "yes")) {
            const path = try a.dupe(u8, d.path);
            if (d.read.len > 0) _ = try callPrefix(it, d.read, d.read_held, try fileArgs(it, path, d.doc_type));
            if (d.dead) return;
            d.modified = true;
            return settle(d, it, path);
        }
    }
    // The file on disk is not the document: it stays modified until a save.
    d.saved_count = null;
    try refresh(d, it);
}

/// Adds the file to the recent documents of the system when the
/// platform has them and the file commands give host paths.
fn addRecent(app: *App, it: *ztcl.Interp, path: []const u8) void {
    @import("documents.zig").noteRecent(app, it, path);
    if (!app.platform.hasRecent()) return;
    if (it.capabilities & @backingInt(ztcl.interp.Capability.file) == 0 or !it.fs.host) return;
    const full = ztcl.fsroot.need(it, path) catch return;
    _ = app.platform.recentAdd(full);
}

/// Asks to save a modified document: true when the caller can go on.
fn askSave(d: *Document, it: *ztcl.Interp) ztcl.Error!bool {
    if (!d.modified) return true;
    const a = it.alloc();
    var words: std.ArrayListUnmanaged(Value) = .empty;
    try words.appendSlice(a, &.{ .{ .str = "tk_messageBox" }, .{ .str = "-type" }, .{ .str = "yesnocancel" }, .{ .str = "-icon" }, .{ .str = "warning" }, .{ .str = "-default" }, .{ .str = "yes" } });
    try words.appendSlice(a, &.{ .{ .str = "-message" }, .{ .str = try std.fmt.allocPrint(a, "Save the changes to {s}?", .{shownName(d)}) } });
    if (d.app_name.len > 0) try words.appendSlice(a, &.{ .{ .str = "-title" }, .{ .str = try a.dupe(u8, d.app_name) } });
    if (window(d)) |w| try words.appendSlice(a, &.{ .{ .str = "-parent" }, .{ .str = try a.dupe(u8, w) } });
    const r = try it.str(try it.callWords(words.items));
    if (d.dead) return false;
    if (std.mem.eql(u8, r, "yes")) return save(d, it);
    return std.mem.eql(u8, r, "no");
}

/// The words of the options of a file dialog.
fn dialogWords(d: *Document, it: *ztcl.Interp, cmd: []const u8) ztcl.Error!std.ArrayListUnmanaged(Value) {
    const a = it.alloc();
    var words: std.ArrayListUnmanaged(Value) = .empty;
    try words.append(a, .{ .str = cmd });
    if (d.filetypes.len > 0) try words.appendSlice(a, &.{ .{ .str = "-filetypes" }, .{ .str = try a.dupe(u8, d.filetypes) } });
    if (d.initialdir.len > 0) try words.appendSlice(a, &.{ .{ .str = "-initialdir" }, .{ .str = try a.dupe(u8, d.initialdir) } });
    if (window(d)) |w| try words.appendSlice(a, &.{ .{ .str = "-parent" }, .{ .str = try a.dupe(u8, w) } });
    return words;
}

fn actNew(d: *Document, it: *ztcl.Interp) ztcl.Error!bool {
    if (!try askSave(d, it)) return false;
    if (d.new.len > 0) _ = try callPrefix(it, d.new, d.new_held, &.{});
    if (d.dead) return false;
    try settle(d, it, "");
    return true;
}

fn open(d: *Document, it: *ztcl.Interp, path_in: []const u8) ztcl.Error!bool {
    if (!try askSave(d, it)) return false;
    var path = path_in;
    if (path.len == 0) {
        const words = try dialogWords(d, it, "tk_getOpenFile");
        path = try it.str(try it.callWords(words.items));
        if (path.len == 0 or d.dead) return false;
    }
    path = try it.alloc().dupe(u8, path);
    if (d.doc_type.len > 0) if (try documents.typeNameOf(d.app, it, path, .open)) |ty| try setType(d, ty);
    if (d.read.len > 0) _ = try callPrefix(it, d.read, d.read_held, try fileArgs(it, path, d.doc_type));
    if (d.dead) return false;
    try settle(d, it, path);
    return true;
}

fn save(d: *Document, it: *ztcl.Interp) ztcl.Error!bool {
    if (d.path.len == 0) return saveAs(d, it);
    return writeTo(d, it, try it.alloc().dupe(u8, d.path));
}

fn saveAs(d: *Document, it: *ztcl.Interp) ztcl.Error!bool {
    const a = it.alloc();
    var words = try dialogWords(d, it, "tk_getSaveFile");
    // The editor types of the app, the type of the document first.
    if (d.filetypes.len == 0) if (try documents.fileTypes(d.app, it, .editor, d.doc_type)) |ft|
        try words.appendSlice(a, &.{ .{ .str = "-filetypes" }, ft });
    if (d.defaultextension.len > 0) try words.appendSlice(a, &.{ .{ .str = "-defaultextension" }, .{ .str = try a.dupe(u8, d.defaultextension) } });
    const initial = if (d.path.len > 0) shownName(d) else try std.fmt.allocPrint(a, "Untitled{s}", .{d.defaultextension});
    try words.appendSlice(a, &.{ .{ .str = "-initialfile" }, .{ .str = try a.dupe(u8, initial) } });
    const path = try a.dupe(u8, try it.str(try it.callWords(words.items)));
    if (path.len == 0 or d.dead) return false;
    // A save as another type changes the type; an error keeps the old one.
    const old = try a.dupe(u8, d.doc_type);
    if (d.doc_type.len > 0) if (try documents.typeNameOf(d.app, it, path, .editor)) |ty| try setType(d, ty);
    return writeTo(d, it, path) catch |e| {
        if (!d.dead) try setType(d, old);
        return e;
    };
}

/// `NAME export ?TYPE? ?PATH?`: writes a copy with `-write PATH TYPE`,
/// with no change of the path, the type, or the modified state.
fn exportTo(d: *Document, it: *ztcl.Interp, ty_in: []const u8, path_in: []const u8) ztcl.Error!bool {
    const a = it.alloc();
    if (d.write.len == 0) return it.fail("document \"{s}\" has no -write", .{d.name});
    var ty = ty_in;
    if (ty.len > 0 and !try documents.canExport(d.app, it, ty)) return it.fail("no document type \"{s}\" to export", .{ty});
    var path = path_in;
    if (path.len == 0) {
        var words = try dialogWords(d, it, "tk_getSaveFile");
        // The types of the export replace the -filetypes of the document.
        if (d.filetypes.len > 0) try words.replaceRange(a, 1, 2, &.{});
        if (try documents.fileTypes(d.app, it, .@"export", ty)) |ft| {
            const list = try it.list(ft);
            const v = if (ty.len > 0) try ztcl.value.newList(a, list[0..1]) else ft;
            try words.appendSlice(a, &.{ .{ .str = "-filetypes" }, v });
        }
        var stem = shownName(d);
        if (d.path.len > 0) if (std.mem.lastIndexOfScalar(u8, stem, '.')) |dot| if (dot > 0) {
            stem = stem[0..dot];
        };
        const ext = if (ty.len > 0) try documents.firstExt(d.app, it, ty) else "";
        const initial = if (ext.len > 0) try std.fmt.allocPrint(a, "{s}.{s}", .{ stem, ext }) else stem;
        try words.appendSlice(a, &.{ .{ .str = "-initialfile" }, .{ .str = try a.dupe(u8, initial) } });
        path = try a.dupe(u8, try it.str(try it.callWords(words.items)));
        if (path.len == 0 or d.dead) return false;
    }
    if (ty.len == 0) ty = try documents.typeNameOf(d.app, it, path, .@"export") orelse
        return it.fail("no document type for \"{s}\"", .{path});
    if (it.capabilities & @backingInt(ztcl.interp.Capability.file) != 0 and (it.fs.host or it.fs.fd >= 0)) {
        try atomicWrite(d, it, path, ty);
    } else _ = try callPrefix(it, d.write, d.write_held, try fileArgs(it, path, ty));
    return !d.dead;
}

fn writeTo(d: *Document, it: *ztcl.Interp, path: []const u8) ztcl.Error!bool {
    if (d.write.len > 0) {
        if (it.capabilities & @backingInt(ztcl.interp.Capability.file) != 0 and (it.fs.host or it.fs.fd >= 0)) {
            try atomicWrite(d, it, path, d.doc_type);
        } else _ = try callPrefix(it, d.write, d.write_held, try fileArgs(it, path, d.doc_type));
    }
    if (d.dead) return false;
    try settle(d, it, path);
    return true;
}

/// The count of the new files of saves, for a name of its own.
var tmp_serial: u32 = 0;

/// Runs `-write` on a new file beside `path`, then renames it over `path`
/// with the permissions of the old file. An error deletes the new file.
fn atomicWrite(d: *Document, it: *ztcl.Interp, path: []const u8, ty: []const u8) ztcl.Error!void {
    const a = it.alloc();
    const dir = try it.str(try it.callWords(&.{ .{ .str = "file" }, .{ .str = "dirname" }, .{ .str = path } }));
    const tail = try it.str(try it.callWords(&.{ .{ .str = "file" }, .{ .str = "tail" }, .{ .str = path } }));
    // A name that no file has: the record and a count, as two programs
    // can save in one folder.
    var tmp: []const u8 = undefined;
    while (true) {
        tmp_serial +%= 1;
        const tmp_name = try std.fmt.allocPrint(a, ".{s}.{x}-{d}.ztk-save", .{ tail, @intFromPtr(d) & 0xffffff, tmp_serial });
        tmp = try a.dupe(u8, try it.str(try it.callWords(&.{ .{ .str = "file" }, .{ .str = "join" }, .{ .str = dir }, .{ .str = tmp_name } })));
        const ex = try it.str(try it.callWords(&.{ .{ .str = "file" }, .{ .str = "exists" }, .{ .str = tmp } }));
        if (!std.mem.eql(u8, ex, "1")) break;
    }
    const tmp_v: Value = .{ .str = try a.dupe(u8, tmp) };
    _ = callPrefix(it, d.write, d.write_held, try fileArgs(it, tmp, ty)) catch |e| {
        // Keep the error of -write: the delete runs with the result saved.
        const res = it.result;
        _ = it.callWords(&.{ .{ .str = "file" }, .{ .str = "delete" }, .{ .str = "-force" }, .{ .str = "--" }, tmp_v }) catch {};
        it.result = res;
        return e;
    };
    // The permissions of the old file, where the platform has them.
    if (it.callWords(&.{ .{ .str = "file" }, .{ .str = "exists" }, .{ .str = path } })) |ex| {
        if (std.mem.eql(u8, it.str(ex) catch "0", "1")) {
            if (it.callWords(&.{ .{ .str = "file" }, .{ .str = "attributes" }, .{ .str = path }, .{ .str = "-permissions" } })) |perm| {
                _ = it.callWords(&.{ .{ .str = "file" }, .{ .str = "attributes" }, tmp_v, .{ .str = "-permissions" }, perm }) catch {};
            } else |_| {}
        }
    } else |_| {}
    _ = it.callWords(&.{ .{ .str = "file" }, .{ .str = "rename" }, .{ .str = "-force" }, .{ .str = "--" }, tmp_v, .{ .str = path } }) catch |e| {
        const res = it.result;
        _ = it.callWords(&.{ .{ .str = "file" }, .{ .str = "delete" }, .{ .str = "-force" }, .{ .str = "--" }, tmp_v }) catch {};
        it.result = res;
        return e;
    };
}

/// Reads the file again, after a question when the document is modified.
fn revert(d: *Document, it: *ztcl.Interp) ztcl.Error!bool {
    if (d.path.len == 0) return it.fail("document \"{s}\" has no file to revert to", .{d.name});
    if (d.modified) {
        const a = it.alloc();
        var words: std.ArrayListUnmanaged(Value) = .empty;
        try words.appendSlice(a, &.{ .{ .str = "tk_messageBox" }, .{ .str = "-type" }, .{ .str = "okcancel" }, .{ .str = "-icon" }, .{ .str = "warning" }, .{ .str = "-default" }, .{ .str = "cancel" } });
        try words.appendSlice(a, &.{ .{ .str = "-message" }, .{ .str = try std.fmt.allocPrint(a, "Revert to the saved version of {s}? The changes since the last save are lost.", .{shownName(d)}) } });
        if (d.app_name.len > 0) try words.appendSlice(a, &.{ .{ .str = "-title" }, .{ .str = try a.dupe(u8, d.app_name) } });
        if (window(d)) |w| try words.appendSlice(a, &.{ .{ .str = "-parent" }, .{ .str = try a.dupe(u8, w) } });
        const r = try it.str(try it.callWords(words.items));
        if (d.dead or !std.mem.eql(u8, r, "ok")) return false;
    }
    const path = try it.alloc().dupe(u8, d.path);
    if (d.read.len > 0) _ = try callPrefix(it, d.read, d.read_held, try fileArgs(it, path, d.doc_type));
    if (d.dead) return false;
    try settle(d, it, path);
    return true;
}

/// `::ztk::priv::document_close NAME`, the close button of the window of
/// a document: runs `close`, and destroys the window when it gives 1.
fn cmdClose(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::document_close name");
    const name = try it.str(argv[1]);
    const app = App.of(it);
    const d = find(it, name) orelse return .{ .str = "" };
    d.busy += 1;
    const w = try it.alloc().dupe(u8, d.window);
    const go = blk: {
        defer {
            d.busy -= 1;
            if (d.dead and d.busy == 0) d.free();
        }
        break :blk try askSave(d, it);
    };
    if (go and app.widgets.get(w) != null) _ = try it.callWords(&.{ .{ .str = "destroy" }, .{ .str = w } });
    return .{ .str = "" };
}
