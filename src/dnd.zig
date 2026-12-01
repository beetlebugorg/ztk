//! Drag and drop (ztk#62), with the names of the `tkdnd` package of Tk:
//!
//!     tkdnd::drop_target register .w ?{DND_Files DND_Text}?
//!     tkdnd::drop_target unregister .w
//!     bind .w <<Drop>> {puts %D}
//!     ztk::dnd drag .w -files [list $path] ?-text text? ?-move bool? ?-command cmd?
//!
//! A widget of the list accepts the types of its entry (`*` is both). The
//! window of its toplevel accepts the union of the types of its widgets,
//! through `dropTypes` of the platform. A `drop` event of the backend
//! goes to the widget at its point, or to the nearest parent on the
//! list, as virtual events with the data in `%D` and `%d`:
//! `<<DropEnter>>` and `<<DropLeave>>` when the drag comes to a target
//! and goes from it, `<<DropPosition>>` as it moves, and at the drop
//! `<<Drop:DND_Files>>` or `<<Drop:DND_Text>>`, then `<<Drop>>`. The data
//! of files is a list of the full host paths, with `/` between the
//! parts, and the data of text is the text. `%x` and `%y` are in the
//! target, and `%X` and `%Y` are in the toplevel.
//!
//! `ztk::dnd drag` on a backend with `dragStart` runs the drag of the
//! system, which also reaches the targets of the same app. A backend
//! with no `dragStart` (the web, X11, headless) gets an in-app drag, and
//! so does a drag that starts in an event of `ztk::inject`: the drag of
//! the system waits for the real mouse, and no button of it is down.
//! An in-app drag works as follows:
//! the command keeps the data in `State.session` and returns. While the
//! session is open, `pointer` sees each motion, release, and key of the
//! App before the dispatcher: a motion moves the drag over the targets
//! of the toplevel, the release of button 1 drops on the target under
//! the pointer, and Escape cancels. The dispatcher still gets each
//! event, so the source keeps its grab and its bindings. At the end,
//! `-command` runs with the action appended: `copy`, `move` (with
//! `-move 1`), or `none` when no target accepts the data.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const Widget = @import("widget.zig").Widget;
const plat = @import("platform/platform.zig");
const event = @import("base/event.zig");
const bind = @import("bind.zig");
const dispatch = @import("dispatch.zig");
const num = @import("base/num.zig");
const Value = ztcl.Value;

const Entry = struct { path: []u8, types: plat.DropTypes };

/// An in-app drag of a backend with no `dragStart`. The strings belong to
/// the gpa of the App.
const Session = struct {
    /// The files, separated by 0, as in a `drop` event.
    files: []u8,
    text: []u8,
    allow_move: bool,
    /// The script of `-command`, or empty.
    command: []u8,

    fn deinit(s: Session, app: *App) void {
        app.gpa.free(s.files);
        app.gpa.free(s.text);
        app.gpa.free(s.command);
    }

    fn offers(s: Session) plat.DropTypes {
        return .{ .files = s.files.len > 0, .text = s.text.len > 0 };
    }
};

/// A mount of the files of one drop of the web page.
const Mount = struct { point: []u8, bytes: []u8 };

pub const State = struct {
    targets: std.ArrayListUnmanaged(Entry) = .empty,
    /// The path of the target under the drag, or empty.
    over: []u8 = &.{},
    session: ?Session = null,
    /// More than 0 while `ztk::inject` delivers an event.
    injecting: u32 = 0,
    /// The mounts of `mountFiles`, the oldest first.
    mounts: std.ArrayListUnmanaged(Mount) = .empty,
    /// The number of the last drop of `mountFiles`.
    drops: u32 = 0,

    pub fn deinit(s: *State, app: *App) void {
        for (s.targets.items) |e| app.gpa.free(e.path);
        s.targets.deinit(app.gpa);
        app.gpa.free(s.over);
        if (s.session) |x| x.deinit(app);
        s.session = null;
        for (s.mounts.items) |m| {
            unmount(app, m.point);
            app.gpa.free(m.point);
            app.gpa.free(m.bytes);
        }
        s.mounts.deinit(app.gpa);
    }

    fn find(s: *State, path: []const u8) ?usize {
        for (s.targets.items, 0..) |e, i| if (std.mem.eql(u8, e.path, path)) return i;
        return null;
    }
};

pub fn cmdDropTarget(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 3) return it.wrongArgs("tkdnd::drop_target register|unregister window ?types?");
    const sub = try it.str(argv[1]);
    const path = try it.str(argv[2]);
    const w = app.lookup(path) orelse return it.fail("bad window path name \"{s}\"", .{path});
    const s = &app.dnd;
    if (std.mem.eql(u8, sub, "register")) {
        if (argv.len > 4) return it.wrongArgs("tkdnd::drop_target register window ?types?");
        var types: plat.DropTypes = .{ .files = true, .text = true };
        if (argv.len == 4) {
            types = .{};
            for (try it.list(argv[3])) |v| {
                const name = try it.str(v);
                if (std.mem.eql(u8, name, "DND_Files")) {
                    types.files = true;
                } else if (std.mem.eql(u8, name, "DND_Text")) {
                    types.text = true;
                } else if (std.mem.eql(u8, name, "*")) {
                    types = .{ .files = true, .text = true };
                } else return it.fail("bad type \"{s}\": must be DND_Files, DND_Text, or *", .{name});
            }
        }
        if (s.find(path)) |i| {
            s.targets.items[i].types = types;
        } else {
            const copy = app.gpa.dupe(u8, path) catch return error.OutOfMemory;
            s.targets.append(app.gpa, .{ .path = copy, .types = types }) catch {
                app.gpa.free(copy);
                return error.OutOfMemory;
            };
        }
        sync(app, w);
        return .{ .str = "" };
    }
    if (std.mem.eql(u8, sub, "unregister")) {
        if (argv.len != 3) return it.wrongArgs("tkdnd::drop_target unregister window");
        if (s.find(path)) |i| {
            app.gpa.free(s.targets.items[i].path);
            _ = s.targets.orderedRemove(i);
        }
        sync(app, w);
        return .{ .str = "" };
    }
    return it.fail("bad option \"{s}\": must be register or unregister", .{sub});
}

/// Sends the union of the types of the targets of the toplevel of `w`.
fn sync(app: *App, w: *Widget) void {
    const top = w.toplevel();
    const win = app.winOf(top) orelse return;
    var all: plat.DropTypes = .{};
    for (app.dnd.targets.items) |e| {
        const tw = app.lookup(e.path) orelse continue;
        if (tw.toplevel() != top) continue;
        all.files = all.files or e.types.files;
        all.text = all.text or e.types.text;
    }
    app.platform.dropTypes(win, all);
}

/// The nearest target at or above `w` that accepts a type of `want`, or null.
fn targetOf(app: *App, w: *Widget, want: plat.DropTypes) ?*Widget {
    var cur: ?*Widget = w;
    while (cur) |c| : (cur = c.parent) {
        const i = app.dnd.find(c.path) orelse continue;
        const t = app.dnd.targets.items[i].types;
        if ((t.files and want.files) or (t.text and want.text)) return c;
    }
    return null;
}

const all_types: plat.DropTypes = .{ .files = true, .text = true };

fn fire(app: *App, w: *Widget, name: []const u8, data: []const u8, x: f32, y: f32) void {
    if (!w.alive()) return;
    const o = dispatch.rootOrigin(w);
    const ix = num.pxFloor(x);
    const iy = num.pxFloor(y);
    const ev: bind.WidgetEvent = .{ .type = .virtual, .widget = w, .virtual = name, .data = data, .x = num.px(@as(i64, ix) - o.x), .y = num.px(@as(i64, iy) - o.y), .root_x = ix, .root_y = iy, .serial = dispatch.nextSerial(app) };
    bind.deliver(app, &ev);
}

fn setOver(app: *App, w: ?*Widget, x: f32, y: f32) void {
    const s = &app.dnd;
    const path: []const u8 = if (w) |t| t.path else "";
    if (std.mem.eql(u8, path, s.over)) return;
    if (app.lookup(s.over)) |old| fire(app, old, "DropLeave", "", x, y);
    app.gpa.free(s.over);
    s.over = app.gpa.dupe(u8, path) catch &.{};
    if (w) |t| fire(app, t, "DropEnter", "", x, y);
}

/// A drag at (x, y) of the toplevel: Enter, Leave, and Position.
fn moveTo(app: *App, top: *Widget, x: f32, y: f32, want: plat.DropTypes) void {
    const under = dispatch.widgetAt(top, num.pxFloor(x), num.pxFloor(y));
    const t = targetOf(app, under, want);
    setOver(app, t, x, y);
    if (t) |w| fire(app, w, "DropPosition", "", x, y);
}

/// A drop at (x, y) of the toplevel. Files go to a target of files, and
/// text to a target of text. Gives false when no target accepts the data.
fn dropAt(app: *App, top: *Widget, x: f32, y: f32, files: []const u8, text: []const u8) bool {
    const under = dispatch.widgetAt(top, num.pxFloor(x), num.pxFloor(y));
    var as_files = files.len > 0;
    var t = targetOf(app, under, .{ .files = as_files, .text = !as_files });
    if (t == null and as_files and text.len > 0) {
        as_files = false;
        t = targetOf(app, under, .{ .text = true });
    }
    setOver(app, null, x, y);
    const w = t orelse return false;
    var data: []const u8 = text;
    var list: std.ArrayListUnmanaged(u8) = .empty;
    defer list.deinit(app.gpa);
    if (as_files) {
        var it = std.mem.splitScalar(u8, files, 0);
        while (it.next()) |p| {
            if (list.items.len > 0) list.append(app.gpa, ' ') catch return false;
            bind.appendQuoted(app.gpa, &list, p) catch return false;
        }
        data = list.items;
    }
    fire(app, w, if (as_files) "Drop:DND_Files" else "Drop:DND_Text", data, x, y);
    fire(app, w, "Drop", data, x, y);
    return true;
}

/// Turns a `drop` event of the backend into the virtual events.
pub fn handleEvent(app: *App, d: anytype, top: *Widget) void {
    switch (d.phase) {
        .enter, .over => moveTo(app, top, d.x, d.y, all_types),
        .leave => setOver(app, null, 0, 0),
        .drop => _ = dropAt(app, top, d.x, d.y, d.files, d.text),
    }
}

/// Sees an input event of `top` before the dispatcher while an in-app
/// drag is open.
pub fn pointer(app: *App, ev: event.Event, top: *Widget) void {
    const s = app.dnd.session orelse return;
    switch (ev) {
        .motion => |m| moveTo(app, top, m.x, m.y, s.offers()),
        .button => |b| if (b.button == 1 and !b.pressed) {
            app.dnd.session = null;
            defer s.deinit(app);
            const dropped = dropAt(app, top, b.x, b.y, s.files, s.text);
            finish(app, s.command, if (!dropped) .none else if (s.allow_move) .move else .copy);
        },
        .key => |k| if (k.pressed and k.keysym == 0xff1b) cancel(app),
        else => {},
    }
}

/// Ends an open in-app drag with the action `none`.
fn cancel(app: *App) void {
    const s = app.dnd.session orelse return;
    app.dnd.session = null;
    defer s.deinit(app);
    setOver(app, null, 0, 0);
    finish(app, s.command, .none);
}

/// A drop of a system drag on a target of the same app is in the queue of
/// the backend when `dragStart` returns. The drop events go to the
/// target now, so `-command` runs after the target has the data. The
/// other events stay in the queue.
fn deliverDrops(app: *App) void {
    app.platform.poll(app.gpa, &app.events) catch return;
    var drops: std.ArrayListUnmanaged(event.Event) = .empty;
    defer drops.deinit(app.gpa);
    var i = app.event_head;
    while (i < app.events.items.len) {
        if (app.events.items[i] == .drop) {
            drops.append(app.gpa, app.events.orderedRemove(i)) catch return;
        } else i += 1;
    }
    for (drops.items) |ev| app.handleEvent(ev);
}

/// Runs `-command` with the action appended.
fn finish(app: *App, command: []const u8, action: plat.DragAction) void {
    if (command.len == 0) return;
    const script = std.mem.concat(app.gpa, u8, &.{ command, " ", @tagName(action) }) catch return;
    defer app.gpa.free(script);
    app.callback(script);
}

/// `ztk::dnd drag window ?-files list? ?-text string? ?-move bool?
/// ?-command script?`: a drag of files or text from a binding of
/// `<B1-Motion>`. A backend with `dragStart` runs the modal loop of the
/// system until the user drops or cancels, runs `-command`, and gives
/// the action of the target: `copy`, `move`, or `none`. Other backends
/// open an in-app drag and give an empty result.
pub fn cmdDnd(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const usage = "ztk::dnd drag window ?-files list? ?-text string? ?-move bool? ?-command script?";
    if (argv.len == 3 and std.mem.eql(u8, try it.str(argv[1]), "read")) return cmdRead(it, try it.str(argv[2]));
    if (argv.len < 3 or !std.mem.eql(u8, try it.str(argv[1]), "drag")) return it.wrongArgs("ztk::dnd drag window ?-option value ...?\" or \"ztk::dnd read path");
    if (argv.len % 2 != 1) return it.wrongArgs(usage);
    const path = try it.str(argv[2]);
    const w = app.find(path) orelse return it.fail("bad window path name \"{s}\"", .{path});
    var d: plat.DragData = .{};
    var command: []const u8 = "";
    var i: usize = 3;
    while (i < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        const v = argv[i + 1];
        if (std.mem.eql(u8, opt, "-files")) {
            const l = try it.list(v);
            const files = try it.alloc().alloc([]const u8, l.len);
            for (l, files) |x, *f| f.* = try it.str(x);
            d.files = files;
        } else if (std.mem.eql(u8, opt, "-text")) {
            d.text = try it.str(v);
        } else if (std.mem.eql(u8, opt, "-move")) {
            const t = try it.str(v);
            d.allow_move = @import("options.zig").parseBool(t) orelse return it.fail("expected boolean value but got \"{s}\"", .{t});
        } else if (std.mem.eql(u8, opt, "-command")) {
            command = try it.str(v);
        } else return it.fail("bad option \"{s}\": must be -command, -files, -move, or -text", .{opt});
    }
    if (d.files.len == 0 and d.text.len == 0) return it.fail("a drag needs -files or -text", .{});
    const top = w.toplevel();
    const win = app.winOf(top) orelse return it.fail("\"{s}\" has no window", .{path});
    if (app.platform.vtable.dragStart) |f| if (app.dnd.injecting == 0) {
        const action = f(app.platform.ptr, win, d);
        deliverDrops(app);
        finish(app, command, action);
        return .{ .str = @tagName(action) };
    };
    // An in-app drag. Each motion of the source calls the command again,
    // so a drag that is open stays as it is.
    if (app.dnd.session != null) return .{ .str = "" };
    const g = app.gpa;
    var files: std.ArrayListUnmanaged(u8) = .empty;
    errdefer files.deinit(g);
    for (d.files, 0..) |p, k| {
        if (k > 0) try files.append(g, 0);
        try files.appendSlice(g, p);
    }
    const text = try g.dupe(u8, d.text);
    errdefer g.free(text);
    const cmd = try g.dupe(u8, command);
    errdefer g.free(cmd);
    app.dnd.session = .{ .files = try files.toOwnedSlice(g), .text = text, .allow_move = d.allow_move, .command = cmd };
    const p = app.dispatch.pointer;
    moveTo(app, top, @floatFromInt(p.x), @floatFromInt(p.y), app.dnd.session.?.offers());
    return .{ .str = "" };
}

/// `ztk::dnd read path`: the bytes of a dropped file as a binary string.
/// A path of a mount (the files of a drop of the web page) comes from the
/// mount. Another path goes through `open`, so the file capability and
/// --root of the program apply, as for `image create photo -file`.
fn cmdRead(it: *ztcl.Interp, path: []const u8) ztcl.Error!Value {
    if (ztcl.vfs.isOurs(path)) {
        const hit = (try ztcl.vfs.find(it, path)) orelse
            return it.failCode("POSIX ENOENT {no such file or directory}", "couldn't open \"{s}\": no such file or directory", .{path});
        return .{ .str = try ztcl.more.fromBytes(it, try ztcl.vfs.read(it, hit, "read", path)) };
    }
    const words = [_]Value{ .{ .str = "::ztk::priv::readbinary" }, .{ .str = path } };
    return it.eval(try it.str(try ztcl.value.newList(it.alloc(), &words)));
}

/// The limits of the files of one drop of the web page.
pub const max_drop_files = 64;
pub const max_file_bytes = 16 << 20;
pub const max_drop_bytes = 32 << 20;
/// The number of drops whose files stay readable. A new drop past it
/// removes the files of the oldest drop.
pub const kept_drops = 4;

/// A browser gives a dropped file with its name and bytes, and no host
/// path. `mountFiles` puts the files of one drop into a zip archive in
/// memory and mounts it at `//zipfs:/drop/N`, so the script reads each
/// file with `open` and `read` at `//zipfs:/drop/N/NAME`. The mount is
/// read-only, and it has only the bytes of the drop. A name loses each
/// `/`, `\`, and NUL, and a repeated name gets the prefix `K-`. Gives
/// the paths, separated by 0, as in a `drop` event. The caller keeps
/// the files under the limits above.
pub fn mountFiles(app: *App, files: []const ztcl.zipwrite.Entry) ![]u8 {
    const g = app.gpa;
    const s = &app.dnd;
    if (files.len == 0 or files.len > max_drop_files) return error.TooMany;
    var total: usize = 0;
    for (files) |f| {
        if (f.data.len > max_file_bytes) return error.TooLarge;
        total += f.data.len;
    }
    if (total > max_drop_bytes) return error.TooLarge;
    var arena_state = std.heap.ArenaAllocator.init(g);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var names: std.ArrayListUnmanaged([]const u8) = .empty;
    const entries = try a.alloc(ztcl.zipwrite.Entry, files.len);
    for (files, entries, 0..) |f, *e, k| {
        var name = try safeName(a, f.name);
        for (names.items) |n| if (std.mem.eql(u8, n, name)) {
            name = try std.fmt.allocPrint(a, "{d}-{s}", .{ k + 1, name });
            break;
        };
        try names.append(a, name);
        e.* = .{ .name = name, .data = f.data };
    }
    const zip = try ztcl.zipwrite.write(a, entries, false);
    const bytes = try g.dupe(u8, zip);
    errdefer g.free(bytes);
    if (s.mounts.items.len >= kept_drops) {
        const old = s.mounts.orderedRemove(0);
        unmount(app, old.point);
        g.free(old.point);
        g.free(old.bytes);
    }
    s.drops += 1;
    const point = try std.fmt.allocPrint(g, "drop/{d}", .{s.drops});
    errdefer g.free(point);
    ztcl.vfs.mountBytes(app.it, point, "", bytes) catch return error.BadArchive;
    s.mounts.append(g, .{ .point = point, .bytes = bytes }) catch |e| {
        unmount(app, point);
        return e;
    };
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(g);
    for (names.items, 0..) |n, k| {
        if (k > 0) try out.append(g, 0);
        try out.print(g, "//zipfs:/{s}/{s}", .{ point, n });
    }
    return out.toOwnedSlice(g);
}

fn safeName(a: std.mem.Allocator, name: []const u8) ![]const u8 {
    const out = try a.dupe(u8, if (name.len == 0) "file" else name);
    for (out) |*c| if (c.* == '/' or c.* == '\\' or c.* == 0) {
        c.* = '_';
    };
    if (std.mem.eql(u8, out, ".") or std.mem.eql(u8, out, "..")) return "file";
    return out;
}

fn unmount(app: *App, point: []const u8) void {
    const ms = &app.it.vfs.mounts;
    for (ms.items, 0..) |m, i| if (std.mem.eql(u8, m.point, point)) {
        _ = ms.orderedRemove(i);
        return;
    };
}
