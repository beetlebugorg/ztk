//! libztk: a shared library with the C API of Tcl 8.6 and the part of
//! the C API of Tk 8.6 that Python's `_tkinter` calls, so a program that
//! links libtcl8.6 and libtk8.6 runs its Tk on ztk with no change
//! (ztk#223). `zig build libztk -Dtcl-api=9.0` or `9.1` gives the
//! libraries of that level (ztk#883): libtcl9.0 and libtcl9tk9.0, and an
//! interp of `Tcl_CreateInterp` of that release, whose `tk_version` and
//! `tk_patchLevel` come from `src/library/tk.tcl`.
//!
//! The library has ztcl and ztk in one shared object, `libtcl8.6.so`, so a
//! program gets one ztcl. It exports the Tcl functions with their names
//! and the Tk functions with the prefix `ztk_`. `libtk8.6.so`
//! (`src/libztk_tk.zig`) is a small library that links it and exports
//! the Tk names, so a program that links libztk records both libraries,
//! as with Tcl and Tk, and runs on either.
//!
//! The Tcl slots come from `ztcl.libtcl.exportAll`, and ztcl has each
//! part that is not UI: the notifier (`Tcl_DoOneEvent`, the timer and
//! file handlers, and the events of other threads) and the bignums
//! (#1680). Each App is an event source of the notifier of ztcl
//! (`lib.notify.addSource`): one pass of its loop, its next timer, and
//! the wait of its platform. The group `first` of this file has the Tk
//! slots, `Tcl_CreateInterp`, which fills `env`, and `Tcl_DeleteInterp`,
//! which frees the App of the interp before the interp. The group `last`
//! has slots that ztcl does not have yet: a slot of ztcl comes first
//! when it exists.
//!
//! `Tk_Init` makes an App of ztk for the interp, with the backend of the
//! environment: the headless backend with `ZTK_HEADLESS=1`, AppKit on
//! macOS, Wayland with `WAYLAND_DISPLAY`, else X11 with `DISPLAY`. The functions follow the
//! manual pages `Tk_Init.3`, `Tk_MainWin.3`, and `DoOneEvent.3`.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const ztk = @import("ztk");
const lib = ztcl.libtcl;
const Shadow = lib.cext.Shadow;
const c = std.c;
const gpa = std.heap.c_allocator;

pub const std_options: std.Options = .{ .logFn = ztcl.vt.noLog };

/// The spare interp of the channel slots of ztcl, when ztcl has it.
pub fn spareInterp() ?*lib.obj.Interp {
    if (comptime @hasDecl(lib.app, "spare")) return lib.app.spare();
    return null;
}

comptime {
    lib.exportAll(.{first}, .{last});
    // The functions outside the stubs tables of Tcl.
    // The Tk functions have the prefix ztk_ here: libtk8.6 (src/libztk_tk.zig)
    // exports the names of Tk and jumps to them.
    for (tk_names) |nm| @export(&@field(first, nm), .{ .name = "ztk_" ++ nm });
}

/// The functions of Tk that libztk has. src/libztk_tk.zig has the same list.
pub const tk_names = .{ "Tk_Init", "Tk_MainWindow", "Tk_MainLoop", "Tk_CreateWindow", "Tk_GetNumMainWindows", "Tk_FindPhoto", "Tk_PhotoPutBlock", "Tk_PhotoPutZoomedBlock", "Tk_PhotoGetImage", "Tk_PhotoBlank", "Tk_PhotoGetSize", "Tk_PhotoSetSize", "Tk_PhotoExpand" };

const OK: c_int = 0;
const ERROR: c_int = 1;

// The flags of Tcl_DoOneEvent (DoOneEvent.3).
const WINDOW_EVENTS = lib.notify.WINDOW_EVENTS;
const TIMER_EVENTS = lib.notify.TIMER_EVENTS;
const IDLE_EVENTS = lib.notify.IDLE_EVENTS;

extern fn fflush(f: ?*anyopaque) callconv(.c) c_int;
extern fn Tcl_Free(p: ?*anyopaque) callconv(.c) void;
extern fn Tcl_NewStringObj(bytes: [*]const u8, len: Size) callconv(.c) *anyopaque;
extern fn Tcl_GetStringFromObj(o: *anyopaque, len: ?*Size) callconv(.c) [*:0]const u8;
extern fn Tcl_SetObjResult(ip: *Shadow, o: *anyopaque) callconv(.c) void;

/// `Tcl_Size` of the level: `int` at 8.6, `ptrdiff_t` at 9.0 and 9.1.
const Size = @typeInfo(@TypeOf(lib.obj.Tcl_NewStringObj)).@"fn".param_types[1].?;

/// The result of `sh` becomes a copy of `text`. Tcl 9 has no function
/// `Tcl_SetResult`, only a macro of `Tcl_SetObjResult`.
fn setResult(sh: *Shadow, text: [*:0]const u8) void {
    Tcl_SetObjResult(sh, Tcl_NewStringObj(text, -1));
}
extern fn Tcl_CreateObjCommand(ip: *Shadow, name: [*:0]const u8, proc: *const ObjProc, data: ?*anyopaque, del: ?*const DeleteProc) callconv(.c) ?*anyopaque;

const ObjProc = fn (?*anyopaque, *Shadow, c_int, [*]const *anyopaque) callconv(.c) c_int;
const StrProc = fn (?*anyopaque, *Shadow, c_int, [*]const [*:0]const u8) callconv(.c) c_int;
const DeleteProc = fn (?*anyopaque) callconv(.c) void;

/// A command of `Tcl_CreateCommand`: its string function, as an object
/// command whose words become strings.
const StrCmd = struct { proc: *const StrProc, data: ?*anyopaque, del: ?*const DeleteProc };

fn strCmdCall(cd: ?*anyopaque, ip: *Shadow, objc: c_int, objv: [*]const *anyopaque) callconv(.c) c_int {
    const sc: *StrCmd = @ptrCast(@alignCast(cd.?));
    const n: usize = @intCast(objc);
    var small: [16][*:0]const u8 = undefined;
    const argv: [][*:0]const u8 = if (n <= small.len) small[0..n] else gpa.alloc([*:0]const u8, n) catch return ERROR;
    defer if (n > small.len) gpa.free(argv);
    for (0..n) |i| argv[i] = Tcl_GetStringFromObj(objv[i], null);
    return sc.proc(sc.data, ip, objc, argv.ptr);
}

fn strCmdDelete(cd: ?*anyopaque) callconv(.c) void {
    const sc: *StrCmd = @ptrCast(@alignCast(cd.?));
    if (sc.del) |d| d(sc.data);
    gpa.destroy(sc);
}

const windows = @import("builtin").os.tag == .windows;

/// Sleeps `us` microseconds.
fn sleepUs(us: i64) void {
    if (windows) return Sleep(@intCast(@max(1, @divFloor(us + 999, 1000))));
    var ts: c.timespec = .{ .sec = @intCast(@divFloor(us, 1_000_000)), .nsec = @intCast(@mod(us, 1_000_000) * 1000) };
    _ = c.nanosleep(&ts, &ts);
}

/// The id of the calling thread, as `Tcl_GetCurrentThread` of ztcl gives
/// it: the thread id of Windows there, else the `pthread_t`.
fn threadId() usize {
    if (windows) return GetCurrentThreadId();
    return @intFromPtr(@as(?*anyopaque, @ptrCast(c.pthread_self())));
}

extern "kernel32" fn Sleep(ms: u32) callconv(.winapi) void;
extern "kernel32" fn GetCurrentThreadId() callconv(.winapi) u32;

// ---------------------------------------------------------------------
// The Apps

const Backend = ztk.backend.Backend;

const Entry = struct {
    it: *ztcl.Interp,
    app: *ztk.App,
    backend: Backend,
    owner: usize,
    /// The Ui of the native C ABI, made at the first `ztk_ui_of`.
    abi_ui: ?*ztk.abi.Ui = null,
};

/// The Ui of the native C ABI (`ztk_*`) of the app of an interp, or
/// null before `Tk_Init`. It lives until `Tcl_DeleteInterp`.
export fn ztk_ui_of(sh: *Shadow) ?*ztk.abi.Ui {
    const it = sh.it;
    lockApps();
    defer apps_lock.unlock();
    for (apps.items) |*e| if (e.it == it) {
        if (e.abi_ui == null) {
            const u = gpa.create(ztk.abi.Ui) catch return null;
            u.* = .init(gpa, e.app);
            e.abi_ui = u;
        }
        return e.abi_ui;
    };
    return null;
}

comptime {
    // The functions of the native C ABI, made at comptime.
    _ = @import("ztk").abi.exports;
}

/// The Apps of `Tk_Init`. Each thread uses only its own entries.
var apps: std.ArrayListUnmanaged(Entry) = .empty;
var apps_lock: std.atomic.Mutex = .unlocked;

fn lockApps() void {
    while (!apps_lock.tryLock()) std.atomic.spinLoopHint();
}

fn appOf(it: *ztcl.Interp) ?*ztk.App {
    lockApps();
    defer apps_lock.unlock();
    for (apps.items) |e| if (e.it == it) return e.app;
    return null;
}

fn envStr(name: [*:0]const u8) ?[]const u8 {
    const v = c.getenv(name) orelse return null;
    return std.mem.span(v);
}

/// The `exit` command of ztk. It runs inside a callback of the interp,
/// so it does not delete the interps, as `Tcl_Exit` of libztcl does: it
/// flushes the standard channels of each interp with an App and of C,
/// and ends the process. The exit handlers do not run.
fn exitNow(code: u8) noreturn {
    lockApps();
    const list = apps.items;
    apps_lock.unlock();
    for (list) |e| _ = e.it.eval("foreach c {stdout stderr} {catch {flush $c}}") catch {};
    // `exit` of the C library hangs here when the command runs inside an
    // `update` of a loop of Python (the turtle demos), so the streams of
    // C are flushed and the process ends at once.
    _ = fflush(null);
    std.c._exit(code);
}

/// The class of "." from the name of the application: the name with
/// its first letter in upper case, as `Tk_Init.3` gives it from `argv0`.
fn classOf(buf: []u8, name: []const u8) []const u8 {
    const n = @min(buf.len, name.len);
    @memcpy(buf[0..n], name[0..n]);
    if (n > 0) buf[0] = std.ascii.toUpper(buf[0]);
    return buf[0..n];
}

fn fail(sh: *Shadow, msg: [*:0]const u8) c_int {
    setResult(sh, msg);
    return ERROR;
}

/// The backend of the system, from the environment of the process. The
/// headless backend follows the clock of the process, so `after 300`
/// waits 300 ms.
fn makeBackend() ztk.backend.Error!Backend {
    return ztk.backend.open(gpa, .{
        .headless = if (envStr("ZTK_HEADLESS")) |v| std.mem.eql(u8, v, "1") else false,
        .wayland_display = envStr("WAYLAND_DISPLAY"),
        .display = envStr("DISPLAY"),
        .xauthority = envStr("XAUTHORITY"),
        .home = envStr("HOME"),
        .runtime_dir = envStr("XDG_RUNTIME_DIR"),
        .bus_address = envStr("DBUS_SESSION_BUS_ADDRESS"),
        .renderer = envStr("ZTK_RENDERER"),
    }, true);
}

/// The Io of the render threads and of the file reads of ztk, made at
/// the first `Tk_Init`.
var threaded: std.Io.Threaded = undefined;
var io_made = false;

fn hostIo() std.Io {
    lockApps();
    defer apps_lock.unlock();
    if (!io_made) {
        threaded = .init(gpa, .{});
        io_made = true;
    }
    return threaded.io();
}

fn tkInit(sh: *Shadow) c_int {
    const it = sh.it;
    if (appOf(it) != null) return OK;
    const backend = makeBackend() catch |e| switch (e) {
        error.NoDisplay => return fail(sh, "no display name and no $DISPLAY environment variable"),
        else => return fail(sh, "couldn't connect to display"),
    };
    // The name of the application is the tail of argv0, as in Tk_Init.3.
    var name: []const u8 = "tk";
    if (it.getVarQuiet("::argv0") catch null) |v| {
        const s = it.str(v) catch "tk";
        const tail = std.fs.path.basename(s);
        if (tail.len > 0) name = tail;
    }
    var cbuf: [128]u8 = undefined;
    const app = ztk.App.init(gpa, it, .{
        .platform = backend.platform(),
        .root_class = classOf(&cbuf, name),
        .app_name = name,
        .on_exit = exitNow,
        .io = hostIo(),
        .render_mode = .threaded,
        .animations = envStr("ZTK_NO_ANIMATION") == null,
    }) catch {
        backend.deinit();
        return fail(sh, "ztk: cannot make the main window");
    };
    // ZTK_SCALE: the scale of the headless window, as the flag --scale of
    // the ztk program gives it, for the pictures of a program in another
    // language. A value out of 0.25 to 16 is skipped.
    if (backend == .headless) {
        if (envStr("ZTK_SCALE")) |v| {
            const s = std.fmt.parseFloat(f32, v) catch 0;
            if (s >= 0.25 and s <= 16) {
                if (app.window) |win| win.scale = s;
            }
        }
    }
    lockApps();
    apps.append(gpa, .{ .it = it, .app = app, .backend = backend, .owner = threadId() }) catch {
        apps_lock.unlock();
        app.deinit();
        backend.deinit();
        return fail(sh, "out of memory");
    };
    apps_lock.unlock();
    // The notifier of ztcl runs the App: the App loop runs the event loop
    // of its interp, so ztcl drops the interp from its own pass (#1680).
    lib.notify.removeInterp(it);
    lib.notify.addSource(.{ .ctx = app, .run = &appRun, .next = &appNext, .wait = &appWait });
    // tk_version and tk_patchLevel follow the release of the interp
    // (src/library/tk.tcl).
    const vars = [_][2][]const u8{
        .{ "::tk_library", "" },
        .{ "::tk_strictMotif", "0" },
    };
    for (vars) |kv| it.setVar(kv[0], .{ .str = kv[1] }) catch {};
    // ZTK_SCRIPT=FILE sources FILE at the first idle time of the loop,
    // after the program made its windows, so a test drives a program
    // with no change to the program.
    if (envStr("ZTK_SCRIPT")) |file| {
        var vals = [_]ztcl.Value{ .{ .str = "after" }, .{ .str = "idle" }, .{ .str = "uplevel" }, .{ .str = "#0" }, .{ .str = "source" }, .{ .str = file } };
        if (ztcl.value.newList(it.alloc(), &vals)) |list| {
            if (it.str(list)) |text| {
                _ = it.eval(text) catch {};
            } else |_| {}
        } else |_| {}
    }
    return OK;
}

/// Sets `env(NAME)` for each variable of the environment of the process.
fn fillEnv(it: *ztcl.Interp) void {
    if ((it.getVarQuiet("::env(PATH)") catch null) != null) return;
    if (windows) return fillEnvWindows(it);
    var p: [*:null]const ?[*:0]const u8 = @ptrCast(c.environ);
    var buf: std.ArrayListUnmanaged(u8) = .empty;
    defer buf.deinit(gpa);
    while (p[0]) |entry| : (p += 1) {
        const e = std.mem.span(entry);
        const eq = std.mem.indexOfScalar(u8, e, '=') orelse continue;
        buf.clearRetainingCapacity();
        buf.print(gpa, "::env({s})", .{e[0..eq]}) catch return;
        const name = it.alloc().dupe(u8, buf.items) catch return;
        const value = it.alloc().dupe(u8, e[eq + 1 ..]) catch return;
        it.setVar(name, .{ .str = value }) catch {};
    }
}

/// `fillEnv` on Windows: the block of `GetEnvironmentStringsW`, in UTF-8.
/// An entry that starts with `=`, such as the folder of a drive, is not
/// a variable.
fn fillEnvWindows(it: *ztcl.Interp) void {
    const block = GetEnvironmentStringsW() orelse return;
    defer _ = FreeEnvironmentStringsW(block);
    var p: [*:0]const u16 = block;
    while (p[0] != 0) {
        const w = std.mem.span(p);
        p += w.len + 1;
        const e = std.unicode.utf16LeToUtf8Alloc(gpa, w) catch continue;
        defer gpa.free(e);
        const eq = std.mem.indexOfScalarPos(u8, e, 1, '=') orelse continue;
        if (e[0] == '=') continue;
        const name = std.fmt.allocPrint(it.alloc(), "::env({s})", .{e[0..eq]}) catch return;
        const value = it.alloc().dupe(u8, e[eq + 1 ..]) catch return;
        it.setVar(name, .{ .str = value }) catch {};
    }
}

extern "kernel32" fn GetEnvironmentStringsW() callconv(.winapi) ?[*:0]const u16;
extern "kernel32" fn FreeEnvironmentStringsW(block: [*:0]const u16) callconv(.winapi) i32;

/// Frees the App of `it`, if it has one.
fn dropApp(it: *ztcl.Interp) void {
    lockApps();
    var found: ?Entry = null;
    for (apps.items, 0..) |e, i| {
        if (e.it == it) {
            found = e;
            _ = apps.swapRemove(i);
            break;
        }
    }
    apps_lock.unlock();
    const e = found orelse return;
    lib.notify.removeSource(e.app);
    if (e.abi_ui) |u| {
        u.deinit();
        gpa.destroy(u);
    }
    e.app.render.flush();
    e.app.deinit();
    e.backend.deinit();
}

// ---------------------------------------------------------------------
// The event source of the Apps
fn myApps(buf: []*ztk.App) []*ztk.App {
    const me = threadId();
    lockApps();
    defer apps_lock.unlock();
    var n: usize = 0;
    for (apps.items) |e| {
        if (n == buf.len) break;
        if (e.owner == me) {
            buf[n] = e.app;
            n += 1;
        }
    }
    return buf[0..n];
}

fn appPass(app: *ztk.App) bool {
    return app.doOneEvent(false) catch |e| {
        app.backgroundError(e);
        return true;
    };
}

/// The `run` of the event source of an App: one pass of its loop, which
/// has the windows and the event loop of its interp.
fn appRun(ctx: ?*anyopaque, flags: c_int) bool {
    if (flags & (WINDOW_EVENTS | TIMER_EVENTS | IDLE_EVENTS) == 0) return false;
    return appPass(@ptrCast(@alignCast(ctx.?)));
}

/// The `next` of the source: the next timer of the App, and at most 5 ms
/// when its interp watches a channel.
fn appNext(ctx: ?*anyopaque) ?i64 {
    const app: *ztk.App = @ptrCast(@alignCast(ctx.?));
    var t = app.loop.nextTimeoutUs();
    if (ztcl.event.hasWatches(app.it)) t = @min(t orelse 5000, 5000);
    return t;
}

/// The `wait` of the source: the wait of the platform for a window
/// event. A platform with no windows sleeps.
fn appWait(ctx: ?*anyopaque, us: i64) void {
    const app: *ztk.App = @ptrCast(@alignCast(ctx.?));
    if (app.platform.live) app.platform.wait(us) else sleepUs(us);
}

// ---------------------------------------------------------------------
// Photos (FindPhoto.3)

const image = ztk.image;

/// `Tk_PhotoImageBlock` of FindPhoto.3.
const PhotoBlock = extern struct {
    pixels: ?[*]u8,
    width: c_int,
    height: c_int,
    pitch: c_int,
    pixel_size: c_int,
    offset: [4]c_int,
};

// The composite rules of Tk_PhotoPutBlock.
const COMPOSITE_OVERLAY: c_int = 0;

/// The App that has photo `p`.
fn appOfPhoto(p: *image.Photo) ?*ztk.App {
    lockApps();
    defer apps_lock.unlock();
    for (apps.items) |e| {
        for (e.app.images.list.items) |q| if (q == p) return e.app;
    }
    return null;
}

fn photoOf(h: ?*anyopaque) ?*image.Photo {
    return @ptrCast(@alignCast(h orelse return null));
}

fn putBlock(sh: ?*Shadow, h: ?*anyopaque, b: *const PhotoBlock, x: c_int, y: c_int, w: c_int, hh: c_int, rule: c_int) c_int {
    const p = photoOf(h) orelse return ERROR;
    const app = appOfPhoto(p) orelse return ERROR;
    const px = b.pixels orelse return OK;
    image.putBlock(app, p, .{ .pixels = px, .width = b.width, .height = b.height, .pitch = b.pitch, .pixel_size = b.pixel_size, .offset = b.offset }, x, y, w, hh, rule == COMPOSITE_OVERLAY) catch {
        if (sh) |ip| setResult(ip, "not enough free memory for image buffer");
        return ERROR;
    };
    return OK;
}

// ---------------------------------------------------------------------
// The exported groups

/// The slots that come before the slots of ztcl.
const first = struct {
    pub fn Tk_Init(sh: *Shadow) callconv(.c) c_int {
        return tkInit(sh);
    }

    /// The token of ".", or null when the interp has no main window.
    pub fn Tk_MainWindow(sh: *Shadow) callconv(.c) ?*anyopaque {
        const app = appOf(sh.it) orelse {
            setResult(sh, "this isn't a Tk application");
            return null;
        };
        const r = app.root orelse {
            setResult(sh, "this isn't a Tk application");
            return null;
        };
        return @ptrCast(r);
    }

    /// A new window (CrtWindow.3). With no parent, the token of the main
    /// window of the interp, which `Tk_Init` made. Else a frame, or a
    /// toplevel when `screen` is not null, named `name` in `parent`.
    pub fn Tk_CreateWindow(sh: *Shadow, parent: ?*anyopaque, name: [*:0]const u8, screen: ?[*:0]const u8) callconv(.c) ?*anyopaque {
        const app = appOf(sh.it) orelse return Tk_MainWindow(sh);
        const pw: *ztk.widget.Widget = @ptrCast(@alignCast(parent orelse return Tk_MainWindow(sh)));
        var buf: [1024]u8 = undefined;
        const sep: []const u8 = if (std.mem.eql(u8, pw.path, ".")) "" else ".";
        const path = std.fmt.bufPrint(&buf, "{s}{s}{s}", .{ pw.path, sep, std.mem.span(name) }) catch return null;
        const cmd: []const u8 = if (screen != null) "toplevel" else "frame";
        var vals = [_]ztcl.Value{ .{ .str = cmd }, .{ .str = path } };
        const list = ztcl.value.newList(sh.it.alloc(), &vals) catch return null;
        const text = sh.it.str(list) catch return null;
        _ = sh.it.eval(text) catch {
            setResult(sh, "can't create window");
            return null;
        };
        return @ptrCast(app.find(path) orelse return null);
    }

    /// Runs events until no main window is left (MainLoop.3).
    pub fn Tk_MainLoop() callconv(.c) void {
        while (Tk_GetNumMainWindows() > 0) _ = lib.notify.slots.Tcl_DoOneEvent(0);
    }

    /// The count of the main windows of the thread that are not deleted.
    pub fn Tk_GetNumMainWindows() callconv(.c) c_int {
        var abuf: [16]*ztk.App = undefined;
        var n: c_int = 0;
        for (myApps(&abuf)) |app| {
            if (app.root != null) n += 1;
        }
        return n;
    }

    pub fn Tk_FindPhoto(sh: *Shadow, name: [*:0]const u8) callconv(.c) ?*anyopaque {
        const app = appOf(sh.it) orelse return null;
        const p = app.images.find(std.mem.span(name)) orelse return null;
        if (!p.isPhoto()) return null;
        return @ptrCast(p);
    }

    pub fn Tk_PhotoPutBlock(sh: ?*Shadow, h: ?*anyopaque, b: *const PhotoBlock, x: c_int, y: c_int, w: c_int, hh: c_int, rule: c_int) callconv(.c) c_int {
        return putBlock(sh, h, b, x, y, w, hh, rule);
    }

    /// The zoom and the subsample are 1 here: a block is put as it is.
    pub fn Tk_PhotoPutZoomedBlock(sh: ?*Shadow, h: ?*anyopaque, b: *const PhotoBlock, x: c_int, y: c_int, w: c_int, hh: c_int, _: c_int, _: c_int, _: c_int, _: c_int, rule: c_int) callconv(.c) c_int {
        return putBlock(sh, h, b, x, y, w, hh, rule);
    }

    /// The pixels of the photo, RGBA, valid until the next change.
    pub fn Tk_PhotoGetImage(h: ?*anyopaque, b: *PhotoBlock) callconv(.c) c_int {
        const p = photoOf(h) orelse return 0;
        b.* = .{ .pixels = if (p.pixels.len > 0) p.pixels.ptr else null, .width = @intCast(p.width), .height = @intCast(p.height), .pitch = @intCast(p.width * 4), .pixel_size = 4, .offset = .{ 0, 1, 2, 3 } };
        return 1;
    }

    pub fn Tk_PhotoBlank(h: ?*anyopaque) callconv(.c) void {
        const p = photoOf(h) orelse return;
        const app = appOfPhoto(p) orelse return;
        image.blank(app, p);
    }

    pub fn Tk_PhotoGetSize(h: ?*anyopaque, w: *c_int, hh: *c_int) callconv(.c) void {
        const p = photoOf(h) orelse return;
        w.* = @intCast(p.width);
        hh.* = @intCast(p.height);
    }

    pub fn Tk_PhotoSetSize(sh: ?*Shadow, h: ?*anyopaque, w: c_int, hh: c_int) callconv(.c) c_int {
        const p = photoOf(h) orelse return ERROR;
        const app = appOfPhoto(p) orelse return ERROR;
        image.setSize(app, p, @intCast(@max(w, 0)), @intCast(@max(hh, 0))) catch {
            if (sh) |ip| setResult(ip, "not enough free memory for image buffer");
            return ERROR;
        };
        return OK;
    }

    pub fn Tk_PhotoExpand(sh: ?*Shadow, h: ?*anyopaque, w: c_int, hh: c_int) callconv(.c) c_int {
        const p = photoOf(h) orelse return ERROR;
        const app = appOfPhoto(p) orelse return ERROR;
        image.expand(app, p, @intCast(@max(w, 0)), @intCast(@max(hh, 0))) catch {
            if (sh) |ip| setResult(ip, "not enough free memory for image buffer");
            return ERROR;
        };
        return OK;
    }

    /// The interp of ztcl, with the global array `env` of the
    /// environment of the process, as in Tcl (tclvars.n). The interp of
    /// libztcl has no `env` array yet.
    pub fn Tcl_CreateInterp() callconv(.c) ?*Shadow {
        const sh = lib.app.slots.Tcl_CreateInterp() orelse return null;
        fillEnv(sh.it);
        return sh;
    }

    pub fn Tcl_DeleteInterp(sh: *Shadow) callconv(.c) void {
        dropApp(sh.it);
        lib.app.slots.Tcl_DeleteInterp(sh);
    }
};

/// The slots that come after the slots of ztcl: a slot of ztcl with the
/// same name is used when it exists.
const last = struct {
    /// CrtCommand.3, over an object command, for a ztcl with no slot of
    /// its own. Pillow's ImageTk makes its command with it.
    pub fn Tcl_CreateCommand(ip: *Shadow, name: [*:0]const u8, proc: *const StrProc, data: ?*anyopaque, del: ?*const DeleteProc) callconv(.c) ?*anyopaque {
        const sc = gpa.create(StrCmd) catch return null;
        sc.* = .{ .proc = proc, .data = data, .del = del };
        return Tcl_CreateObjCommand(ip, name, &strCmdCall, sc, &strCmdDelete);
    }
};
