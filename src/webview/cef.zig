//! The Chromium engine of `ztk::webview`: CEF, the Chromium Embedded
//! Framework, from the package `chromium` of `ztk get` (ztk#1871). The
//! program holds no part of CEF and links none of it. `open` finds the
//! newest version of the package in the cache of the user and loads its
//! library with `dlopen`.
//!
//! CEF draws offscreen ("windowless rendering"), so the page goes
//! through the frame path of the other engines:
//!
//!   - `open` loads `libcef.so`, selects the version 15600 of the C API
//!     (`cef_api_hash`), and calls `cef_initialize` on the main thread
//!     with `multi_threaded_message_loop`: CEF runs its own UI thread,
//!     and the main loop of ztk stays as it is. Chromium uses the
//!     headless platform of Ozone and no GPU, so it needs no display.
//!   - The subprocesses of Chromium (the renderer, the GPU and network
//!     services) are this program: `browser_subprocess_path` is the
//!     program itself, and `subprocessMain`, at the start of `main`,
//!     gives each one to `cef_execute_process`. `ZTK_CEF_DIR` tells a
//!     subprocess where the library is.
//!   - Each call of the main thread is a task (`cef_post_task`) on the
//!     UI thread of CEF. A task owns its copies of the texts. A command
//!     before the browser exists waits in the view.
//!   - `on_paint` gives the page in premultiplied BGRA. The view keeps
//!     it as straight RGBA, and one `.frame` message goes to the hub
//!     until the main thread takes the frame.
//!   - The bridge: in the renderer, `on_context_created` of the main
//!     frame adds the function `ztkCef` to the page and runs
//!     `bridge.js`. `ztkCef(text)` sends a process message to the
//!     browser process, where `on_process_message_received` gives the
//!     text to the hub.
//!
//! On macOS CEF has no loop on its own thread: its UI thread is the main
//! thread of ztk, which runs `cef_do_message_loop_work` when CEF asks
//! for it (`external_message_pump`, `cef_mac.zig`), so each task and
//! each handler runs on the main thread. The library is the framework
//! of the package; the subprocesses are this program, as on Linux, with
//! no helper app. A key gives CEF the key code of macOS (`wk.special`),
//! because CEF makes an NSEvent of it.
//!
//! The types of the C API are in `cef_capi_linux.zig` and
//! `cef_capi_macos.zig`, which `tools/cef-capi.tcl` writes from the
//! headers of CEF. This version runs on Linux with glibc and on macOS;
//! Windows comes later.
//!
//! References: the C API of CEF (BSD license, `include/capi/` of the
//! package), and its rule of the reference counts: a struct that a
//! function of CEF gives has one reference for the caller, and a struct
//! that the caller gives to CEF passes its reference.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const packages = @import("../bundle/packages.zig");
const hub = @import("hub.zig");
const is_mac = builtin.os.tag == .macos;
const c = if (is_mac) @import("cef_capi_macos.zig") else @import("cef_capi_linux.zig");
const mac = @import("cef_mac.zig");

/// Linux with glibc (a static program of musl has no `dlopen` of a
/// glibc library), and macOS.
pub const supported = (builtin.os.tag == .linux and builtin.abi.isGnu()) or is_mac;

/// The version of the C API of CEF that the types are for.
const api_version = 15600;

const gpa = std.heap.c_allocator;

var reason_buf: [512]u8 = undefined;
var reason_text: []const u8 = "the Chromium engine is not in this build";
var version_buf: [96]u8 = undefined;
var version_text: []const u8 = "chromium";

pub fn reason() []const u8 {
    return reason_text;
}

pub fn name() []const u8 {
    return version_text;
}

fn setReason(comptime fmt: []const u8, args: anytype) void {
    reason_text = std.fmt.bufPrint(&reason_buf, fmt, args) catch "the Chromium engine is not available";
}

/// The folder of the newest version of the package in the cache with the
/// ABI of this ztk (`packages.abi`), or null. The package `chromium-codecs` (H.264 and AAC, ztk#1900) comes
/// first when it is installed, then `chromium`. The cache comes from
/// HOME, XDG_CACHE_HOME, and LOCALAPPDATA.
pub fn packageFolder(io: std.Io, a: std.mem.Allocator) ?[]const u8 {
    if (comptime !builtin.link_libc) return null;
    const target = packages.hostTarget() orelse return null;
    var env: std.process.Environ.Map = .init(a);
    inline for (.{ "HOME", "XDG_CACHE_HOME", "LOCALAPPDATA" }) |k| {
        if (std.c.getenv(k)) |v| env.put(k, std.mem.span(v)) catch return null;
    }
    inline for (.{ "chromium-codecs", "chromium" }) |n| {
        const p = comptime packages.find(n).?;
        const vs = packages.installed(p, io, a, &env, target) catch &[_][]const u8{};
        // The newest version with the ABI of this ztk: a newer major
        // version of the package waits for a newer ztk.
        for (vs) |v| {
            const dir = packages.folder(p, a, &env, v, target) catch continue;
            if (packages.abiOf(io, a, dir) == packages.abi) return dir;
        }
    }
    return null;
}

// ---- The library ----

const Fns = struct {
    cef_api_hash: *const fn (c_int, c_int) callconv(.c) [*c]const u8,
    cef_execute_process: *const fn ([*c]const c.cef_main_args_t, [*c]c.cef_app_t, ?*anyopaque) callconv(.c) c_int,
    cef_initialize: *const fn ([*c]const c.cef_main_args_t, [*c]const c.cef_settings_t, [*c]c.cef_app_t, ?*anyopaque) callconv(.c) c_int,
    cef_post_task: *const fn (c.cef_thread_id_t, [*c]c.cef_task_t) callconv(.c) c_int,
    cef_browser_host_create_browser: *const fn ([*c]const c.cef_window_info_t, [*c]c.cef_client_t, [*c]const c.cef_string_t, [*c]const c.cef_browser_settings_t, ?*anyopaque, ?*anyopaque) callconv(.c) c_int,
    cef_string_utf8_to_utf16: *const fn ([*c]const u8, usize, [*c]c.cef_string_utf16_t) callconv(.c) c_int,
    cef_string_userfree_utf16_free: *const fn (c.cef_string_userfree_utf16_t) callconv(.c) void,
    cef_process_message_create: *const fn ([*c]const c.cef_string_t) callconv(.c) [*c]c.cef_process_message_t,
    cef_v8_value_create_function: *const fn ([*c]const c.cef_string_t, [*c]c.cef_v8_handler_t) callconv(.c) [*c]c.cef_v8_value_t,
    cef_v8_context_get_current_context: *const fn () callconv(.c) [*c]c.cef_v8_context_t,
    cef_do_message_loop_work: *const fn () callconv(.c) void,
};

/// The library in the folder of the package: `libcef.so`, or the
/// framework on macOS.
const lib_name = if (is_mac) "Chromium Embedded Framework.framework/Chromium Embedded Framework" else "libcef.so";

var f: Fns = undefined;
var lib: ?std.DynLib = null;
var state: enum { closed, ready, failed } = .closed;

/// Loads `libcef.so` of the folder `dir` and its functions, and selects
/// the version of the C API.
fn loadLib(dir: []const u8) bool {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = std.fmt.bufPrint(&buf, "{s}/" ++ lib_name, .{dir}) catch return false;
    var d = std.DynLib.open(path) catch {
        setReason("the Chromium engine of {s} does not load (" ++ lib_name ++ ")", .{dir});
        return false;
    };
    const info = @typeInfo(Fns).@"struct";
    inline for (info.field_names, info.field_types) |fname, ftype| {
        @field(f, fname) = d.lookup(ftype, fname) orelse {
            setReason("the Chromium engine of {s} has no " ++ fname, .{dir});
            d.close();
            return false;
        };
    }
    lib = d;
    _ = f.cef_api_hash(api_version, 0);
    return true;
}

// ---- Strings ----

/// A string of CEF from UTF-8. The caller calls `freeStr`.
fn str(s: []const u8) c.cef_string_t {
    var out: c.cef_string_t = .{};
    _ = f.cef_string_utf8_to_utf16(s.ptr, s.len, &out);
    return out;
}

fn freeStr(s: *c.cef_string_t) void {
    if (s.dtor) |d| d(s.str);
    s.* = .{};
}

/// UTF-8 of a string of CEF, in `a`.
fn utf8(a: std.mem.Allocator, s: [*c]const c.cef_string_t) []u8 {
    if (s == null or s.*.str == null or s.*.length == 0) return &.{};
    return std.unicode.utf16LeToUtf8Alloc(a, s.*.str[0..s.*.length]) catch &.{};
}

/// UTF-8 of a string that CEF gave to the caller, which this frees.
fn utf8Free(a: std.mem.Allocator, s: c.cef_string_userfree_t) []u8 {
    if (s == null) return &.{};
    defer f.cef_string_userfree_utf16_free(s);
    return utf8(a, s);
}

// ---- Reference counts ----

/// The base of a struct whose count does not change: the app and its
/// handlers live as long as the program, and the handlers of a view as
/// long as its browser.
fn staticBase(comptime T: type) c.cef_base_ref_counted_t {
    return .{ .size = @sizeOf(T), .add_ref = noRef, .release = noRelease, .has_one_ref = yes, .has_at_least_one_ref = yes };
}
fn noRef(_: [*c]c.cef_base_ref_counted_t) callconv(.c) void {}
fn noRelease(_: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
    return 0;
}
fn yes(_: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
    return 1;
}

/// Gives back the reference of a struct that a function of CEF gave.
fn release(p: anytype) void {
    if (p == null) return;
    const b: [*c]c.cef_base_ref_counted_t = @ptrCast(p);
    _ = b.*.release.?(b);
}

// ---- The app, in each process ----

var app: c.cef_app_t = undefined;
var render_process: c.cef_render_process_handler_t = undefined;
var v8_handler: c.cef_v8_handler_t = undefined;
var browser_process: c.cef_browser_process_handler_t = undefined;

fn initApp() void {
    app = .{ .base = staticBase(c.cef_app_t), .on_before_command_line_processing = onCommandLine, .get_render_process_handler = getRenderProcess, .get_browser_process_handler = getBrowserProcess };
    browser_process = .{ .base = staticBase(c.cef_browser_process_handler_t), .on_schedule_message_pump_work = onSchedule };
    render_process = .{ .base = staticBase(c.cef_render_process_handler_t), .on_context_created = onContextCreated };
    v8_handler = .{ .base = staticBase(c.cef_v8_handler_t), .execute = onV8Call };
}

fn onCommandLine(_: [*c]c.cef_app_t, _: [*c]const c.cef_string_t, cl: [*c]c.struct__cef_command_line_t) callconv(.c) void {
    // The headless platform of Ozone draws with no display, and the
    // offscreen path needs no GPU.
    // macOS: the keychain of the user is not asked for the storage of
    // the profile. The GPU stays on: the page draws on the GPU into an
    // IOSurface that the window shows (ztk#2402); a view with no surface
    // still gets its pixels from `on_paint`.
    const pairs: []const [2][]const u8 = if (is_mac)
        &.{.{ "use-mock-keychain", "" }}
    else
        &.{ .{ "ozone-platform", "headless" }, .{ "disable-gpu", "" }, .{ "disable-gpu-compositing", "" } };
    for (pairs) |p| {
        var k = str(p[0]);
        defer freeStr(&k);
        if (p[1].len == 0) {
            cl.*.append_switch.?(cl, &k);
        } else {
            var v = str(p[1]);
            defer freeStr(&v);
            cl.*.append_switch_with_value.?(cl, &k, &v);
        }
    }
}

fn getBrowserProcess(_: [*c]c.cef_app_t) callconv(.c) [*c]c.cef_browser_process_handler_t {
    return &browser_process;
}

/// macOS: CEF asks for `cef_do_message_loop_work` in `delay_ms`
/// (`cef_mac.zig`). Linux runs the loop of CEF on its own thread.
fn onSchedule(_: [*c]c.cef_browser_process_handler_t, delay_ms: i64) callconv(.c) void {
    if (is_mac) mac.schedule(delay_ms);
}

fn doWork() callconv(.c) void {
    f.cef_do_message_loop_work();
}

fn getRenderProcess(_: [*c]c.cef_app_t) callconv(.c) [*c]c.cef_render_process_handler_t {
    return &render_process;
}

// ---- The renderer: the bridge ----

const bridge_js: []const u8 = @embedFile("bridge.js");

/// Adds `ztkCef` to the main frame of each page, and runs the bridge.
fn onContextCreated(_: [*c]c.cef_render_process_handler_t, _: [*c]c.cef_browser_t, frame: [*c]c.cef_frame_t, ctx: [*c]c.cef_v8_context_t) callconv(.c) void {
    if (frame.*.is_main.?(frame) == 0) return;
    const global = ctx.*.get_global.?(ctx);
    defer release(global);
    var fname = str("ztkCef");
    defer freeStr(&fname);
    const func = f.cef_v8_value_create_function(&fname, &v8_handler);
    _ = global.*.set_value_bykey.?(global, &fname, func, c.V8_PROPERTY_ATTRIBUTE_NONE);
    var code = str(bridge_js);
    defer freeStr(&code);
    var url = str("ztk://bridge.js");
    defer freeStr(&url);
    var ret: [*c]c.cef_v8_value_t = null;
    var exc: [*c]c.cef_v8_exception_t = null;
    _ = ctx.*.eval.?(ctx, &code, &url, 0, &ret, &exc);
    release(ret);
    release(exc);
}

/// `ztkCef(text)`: sends the text to the browser process.
fn onV8Call(_: [*c]c.cef_v8_handler_t, _: [*c]const c.cef_string_t, _: [*c]c.cef_v8_value_t, n: usize, args: [*c]const [*c]c.cef_v8_value_t, _: [*c][*c]c.cef_v8_value_t, _: [*c]c.cef_string_t) callconv(.c) c_int {
    if (n < 1 or args[0].*.is_string.?(args[0]) == 0) return 1;
    const text = args[0].*.get_string_value.?(args[0]);
    defer if (text != null) f.cef_string_userfree_utf16_free(text);
    const ctx = f.cef_v8_context_get_current_context();
    if (ctx == null) return 1;
    defer release(ctx);
    const fr = ctx.*.get_frame.?(ctx);
    if (fr == null) return 1;
    defer release(fr);
    var mname = str("ztk");
    defer freeStr(&mname);
    const msg = f.cef_process_message_create(&mname);
    const list = msg.*.get_argument_list.?(msg);
    _ = list.*.set_string.?(list, 0, text);
    release(list);
    fr.*.send_process_message.?(fr, c.PID_BROWSER, msg);
    return 1;
}

/// The start of a subprocess of Chromium: when the arguments have
/// `--type=` and `ZTK_CEF_DIR` names the package, runs the process of
/// CEF and gives its exit code. Else null: the program runs as usual.
pub fn subprocessMain(argv: []const [:0]const u8) ?u8 {
    if (comptime !supported) return null;
    var sub = false;
    for (argv) |a| {
        if (std.mem.startsWith(u8, a, "--type=")) sub = true;
    }
    if (!sub) return null;
    const dir = std.c.getenv("ZTK_CEF_DIR") orelse return null;
    if (!loadLib(std.mem.span(dir))) return 1;
    initApp();
    const ptrs = gpa.alloc([*c]u8, argv.len + 1) catch return 1;
    for (argv, 0..) |a, i| ptrs[i] = @constCast(a.ptr);
    ptrs[argv.len] = null;
    const args: c.cef_main_args_t = .{ .argc = @intCast(argv.len), .argv = ptrs.ptr };
    const code = f.cef_execute_process(&args, &app, null);
    return @intCast(std.math.clamp(code, 0, 255));
}

// ---- The browser process ----

pub fn open(io_or_null: ?std.Io) error{Unavailable}!void {
    switch (state) {
        .ready => return,
        .failed => return error.Unavailable,
        .closed => {},
    }
    const io = io_or_null orelse {
        setReason("the Chromium engine needs the I/O of the app", .{});
        return error.Unavailable;
    };
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const dir = packageFolder(io, arena.allocator()) orelse {
        setReason("the Chromium engine is not installed: run `ztk get chromium`", .{});
        return error.Unavailable;
    };
    if (comptime !supported) {
        setReason("the Chromium engine of {s} runs on Linux and macOS for now", .{dir});
        return error.Unavailable;
    }
    state = .failed;
    if (!start(io, arena.allocator(), dir)) return error.Unavailable;
    state = .ready;
}

fn start(io: std.Io, a: std.mem.Allocator, dir: []const u8) bool {
    if (!loadLib(dir)) return false;
    initApp();
    // The subprocesses find the library through this variable.
    const dir_z = a.dupeSentinel(u8, dir, 0) catch return false;
    _ = setenv("ZTK_CEF_DIR", dir_z, 1);
    const exe = std.process.executablePathAlloc(io, a) catch {
        setReason("the Chromium engine needs the path of this program", .{});
        return false;
    };
    // The profile of Chromium (its cache and its storage) is next to the
    // versions of the package, so an update keeps it.
    const profile = std.fs.path.join(a, &.{ dir, "..", "..", "profile" }) catch return false;
    std.Io.Dir.cwd().createDirPath(io, profile) catch {};
    const exe_z = a.dupeSentinel(u8, exe, 0) catch return false;
    var argv = [_][*c]u8{@constCast(exe_z.ptr)};
    const args: c.cef_main_args_t = .{ .argc = 1, .argv = &argv };
    var s: c.cef_settings_t = .{};
    s.size = @sizeOf(c.cef_settings_t);
    // The sandbox of Chromium on Linux needs chrome-sandbox with the set
    // user id of root, which a download into a cache cannot have.
    s.no_sandbox = 1;
    // macOS has no loop of CEF on its own thread: the main loop of ztk
    // runs its work (`cef_mac.zig`).
    if (is_mac) {
        s.external_message_pump = 1;
        s.framework_dir_path = str(std.fs.path.join(a, &.{ dir, "Chromium Embedded Framework.framework" }) catch return false);
    } else s.multi_threaded_message_loop = 1;
    s.windowless_rendering_enabled = 1;
    s.command_line_args_disabled = 1;
    s.log_severity = c.LOGSEVERITY_ERROR;
    s.browser_subprocess_path = str(exe);
    // The resources and the locales: in the folder of the package, or in
    // Resources of the framework on macOS.
    const res = if (is_mac) std.fs.path.join(a, &.{ dir, "Chromium Embedded Framework.framework", "Resources" }) catch return false else dir;
    s.resources_dir_path = str(res);
    s.locales_dir_path = str(if (is_mac) res else std.fs.path.join(a, &.{ dir, "locales" }) catch return false);
    s.root_cache_path = str(profile);
    s.cache_path = str(profile);
    s.log_file = str(std.fs.path.join(a, &.{ profile, "cef.log" }) catch return false);
    defer inline for (.{ "browser_subprocess_path", "resources_dir_path", "locales_dir_path", "root_cache_path", "cache_path", "log_file", "framework_dir_path" }) |n| freeStr(&@field(s, n));
    if (is_mac and !mac.open(doWork)) {
        setReason("the Chromium engine needs the run loop of macOS", .{});
        return false;
    }
    if (f.cef_initialize(&args, &s, &app, null) != 1) {
        setReason("the Chromium engine of {s} did not start (see {s}/cef.log)", .{ dir, profile });
        return false;
    }
    // The folder is packages/NAME/VERSION/TARGET.
    const vdir = std.fs.path.dirname(dir) orelse dir;
    const v = std.mem.trimStart(u8, std.fs.path.basename(vdir), "v");
    const codecs = std.mem.eql(u8, std.fs.path.basename(std.fs.path.dirname(vdir) orelse vdir), "chromium-codecs");
    version_text = std.fmt.bufPrint(&version_buf, "chromium {s}{s}", .{ v, if (codecs) " codecs" else "" }) catch "chromium";
    return true;
}

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;

// ---- Views ----

pub const Options = struct {
    bridge: [:0]const u8,
    devtools: bool = false,
    intercept: bool = false,
    background: [4]u8 = .{ 255, 255, 255, 255 },
    /// Draws into an IOSurface of its own (`surface`) in place of a
    /// frame of pixels, on macOS (ztk#2402).
    surface: bool = false,
};
pub const Mods = packed struct(u8) { shift: bool = false, lock: bool = false, control: bool = false, alt: bool = false, super: bool = false, _pad: u3 = 0 };
pub const PointerKind = enum(u8) { motion, press, release, enter, leave };

/// A view: the browser of CEF and its handlers, which the UI thread of
/// CEF owns, and the last frame, which the lock guards.
pub const View = struct {
    id: u32,
    /// The references to the view: one of ztk until `on_before_close`,
    /// and one for each reference of CEF to the client or a handler. CEF
    /// calls the handlers after `on_before_close`, so the view is freed
    /// only when the last reference goes.
    refs: std.atomic.Value(u32) = .init(1),
    client: c.cef_client_t = .{},
    render: c.cef_render_handler_t = .{},
    life: c.cef_life_span_handler_t = .{},
    load: c.cef_load_handler_t = .{},
    display: c.cef_display_handler_t = .{},
    request: c.cef_request_handler_t = .{},
    /// `.w traffic on`: the handler of the resources gives each request
    /// to the hub. It runs on the IO thread of CEF.
    resource: c.cef_resource_request_handler_t = .{},
    traffic: std.atomic.Value(bool) = .init(false),
    /// The time of `traffic on`, and the start and the response of each
    /// request in flight, by the id of the request.
    traffic_t0: std.atomic.Value(i64) = .init(0),
    times_mu: std.atomic.Mutex = .unlocked,
    times: std.AutoHashMapUnmanaged(u64, [2]i64) = .empty,
    /// `-request`: each request waits for the answer of the script. The
    /// requests that wait, by token, and the responses of Tcl, by the id
    /// of the request, are under `times_mu` too.
    control: std.atomic.Value(bool) = .init(false),
    asks: std.AutoHashMapUnmanaged(u64, Ask) = .empty,
    served: std.AutoHashMapUnmanaged(u64, Reply) = .empty,
    next_ask: u64 = 1,
    /// The observer of the DevTools Protocol, added at the first call or
    /// event handler, on the UI thread.
    devtools: c.cef_dev_tools_message_observer_t = .{},
    devtools_reg: [*c]c.cef_registration_t = null,
    /// `-downloads`: the folder of the downloads, or null to block them.
    /// The UI thread uses it.
    download: c.cef_download_handler_t = .{},
    downloads_dir: ?[]u8 = null,
    /// The browser, from `on_after_created`, on the UI thread.
    browser: [*c]c.cef_browser_t = null,
    /// The size of the page in logical pixels, and the scale.
    w: c_int = 400,
    h: c_int = 300,
    zoom: f32 = 1,
    intercept: bool = false,
    /// A URL that the answer of `-navigate` allowed: its navigation does
    /// not wait.
    allowed: ?[]u8 = null,
    /// The data URL of the page of `html`, and the URL that `url` gives
    /// for it: the base URL, or about:blank.
    data_url: ?[]u8 = null,
    page_url: ?[]u8 = null,
    /// False until the first `load` or `html`: the blank page of the
    /// create gives no events.
    started: bool = false,
    /// True when `load` asked for about:blank: the events of the blank
    /// page of the create do not count.
    blank_ok: bool = false,
    /// The navigations that wait for `decide`, by their token.
    waits: std.AutoHashMapUnmanaged(u64, []u8) = .empty,
    next_token: u64 = 1,
    /// The commands before the browser exists.
    pending: std.ArrayListUnmanaged(*Task) = .empty,
    closing: bool = false,
    mutex: std.atomic.Mutex = .unlocked,
    /// The last frame in straight RGBA, `fw` by `fh`.
    frame: []u8 = &.{},
    fw: u32 = 0,
    fh: u32 = 0,
    frame_new: bool = false,
    frame_sent: bool = false,
    /// The union of the dirty rects of CEF since the last `takeFrame`
    /// (x0, y0, x1, y1; empty when x1 is 0), and the part that the last
    /// `takeFrame` copied (x, y, w, h), or null for all of the frame.
    dirty: [4]u32 = .{ 0, 0, 0, 0 },
    taken: ?[4]u32 = null,
    /// The mouse buttons that are down, as flags of CEF.
    buttons: u32 = 0,
    /// The fractions of a pixel of the scroll that wait for the next event.
    wheel_rest: [2]f32 = .{ 0, 0 },
    /// The page without the popup (the list of a `<select>`), in
    /// premultiplied BGRA as CEF gives it, `fw` by `fh`.
    page: []u8 = &.{},
    /// The popup: its pixels (BGRA), its size in device pixels, and its
    /// place in logical pixels of the view. `popup_on` is false when the
    /// page has no popup open.
    popup: []u8 = &.{},
    pw: u32 = 0,
    ph: u32 = 0,
    popup_rect: c.cef_rect_t = .{},
    popup_on: bool = false,
    /// With `Options.surface`: CEF draws into IOSurfaces, and the view
    /// copies each frame into surfaces of its own (`cef_mac.Copier`): the
    /// last copy of the page and of the popup.
    shared: bool = false,
    surf: ?*anyopaque = null,
    psurf: ?*anyopaque = null,
    copier: if (is_mac) mac.Copier else void = if (is_mac) .{} else {},
    pcopier: if (is_mac) mac.Copier else void = if (is_mac) .{} else {},

    fn lock(v: *View) void {
        while (!v.mutex.tryLock()) std.atomic.spinLoopHint();
    }
};

fn viewOf(comptime field: []const u8, p: anytype) *View {
    const T = @FieldType(View, field);
    return @alignCast(@fieldParentPtr(field, @as(*T, @ptrCast(p))));
}

/// The base of the client or a handler of a view: each reference counts
/// on the view. The base is the first field of each struct of CEF, so a
/// pointer to the base is a pointer to the struct.
fn viewBase(comptime field: []const u8) c.cef_base_ref_counted_t {
    const S = struct {
        fn of(b: [*c]c.cef_base_ref_counted_t) *View {
            return viewOf(field, b);
        }
        fn add(b: [*c]c.cef_base_ref_counted_t) callconv(.c) void {
            _ = of(b).refs.fetchAdd(1, .monotonic);
        }
        fn rel(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
            return @intFromBool(unref(of(b)));
        }
        fn one(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
            return @intFromBool(of(b).refs.load(.acquire) == 1);
        }
        fn any(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
            return @intFromBool(of(b).refs.load(.acquire) >= 1);
        }
    };
    return .{ .size = @sizeOf(@FieldType(View, field)), .add_ref = S.add, .release = S.rel, .has_one_ref = S.one, .has_at_least_one_ref = S.any };
}

/// Drops a reference to a view, and frees the view at the last one.
fn unref(v: *View) bool {
    if (v.refs.fetchSub(1, .acq_rel) != 1) return false;
    v.times.deinit(gpa);
    v.asks.deinit(gpa);
    var sv = v.served.valueIterator();
    while (sv.next()) |r| r.free();
    v.served.deinit(gpa);
    gpa.destroy(v);
    return true;
}

/// Adds a reference for CEF to the struct `field` of a view, and gives
/// the struct: CEF releases the struct that a getter gives once more
/// than it adds to it.
fn share(v: *View, comptime field: []const u8) *@FieldType(View, field) {
    _ = v.refs.fetchAdd(1, .monotonic);
    return &@field(v, field);
}

pub fn create(id: u32, o: Options) !*View {
    if (comptime !supported) return error.Unavailable;
    if (state != .ready) return error.Unavailable;
    const v = try gpa.create(View);
    v.* = .{ .id = id, .intercept = o.intercept, .shared = o.surface and is_mac };
    v.client = .{ .base = viewBase("client"), .get_render_handler = getRender, .get_life_span_handler = getLife, .get_load_handler = getLoad, .get_display_handler = getDisplay, .get_request_handler = getRequest, .get_download_handler = getDownload, .on_process_message_received = onMessage };
    v.download = .{ .base = viewBase("download"), .can_download = canDownload, .on_before_download = onBeforeDownload, .on_download_updated = onDownloadUpdated };
    v.render = .{ .base = viewBase("render"), .get_view_rect = viewRect, .get_screen_info = screenInfo, .on_paint = onPaint, .on_popup_show = onPopupShow, .on_popup_size = onPopupSize, .on_accelerated_paint = onAcceleratedPaint };
    v.life = .{ .base = viewBase("life"), .on_after_created = onCreated, .on_before_close = onBeforeClose, .on_before_popup = onBeforePopup };
    v.load = .{ .base = viewBase("load"), .on_load_end = onLoadEnd };
    v.display = .{ .base = viewBase("display"), .on_title_change = onTitle, .on_address_change = onAddress, .on_cursor_change = onCursor };
    v.request = .{ .base = viewBase("request"), .on_before_browse = onBeforeBrowse, .on_render_process_terminated = onTerminated, .get_resource_request_handler = getResource };
    v.devtools = .{ .base = viewBase("devtools"), .on_dev_tools_message = onDevtoolsMessage, .on_dev_tools_method_result = onDevtoolsResult, .on_dev_tools_event = onDevtoolsEvent };
    v.resource = .{ .base = viewBase("resource"), .on_before_resource_load = onResourceStart, .get_resource_handler = getServed, .on_resource_response = onResourceResponse, .on_resource_load_complete = onResourceEnd };
    post(.{ .v = v, .op = .create, .bg = o.background });
    return v;
}

// ---- Tasks on the UI thread ----

const Op = enum { create, destroy, resize, load, html, run, back, forward, reload, stop, intercept, decide, pointer, scroll, key, focus, devtools, downloads };

const Cmd = struct {
    v: *View,
    op: Op,
    a: []u8 = &.{},
    b: []u8 = &.{},
    i: [6]i64 = .{ 0, 0, 0, 0, 0, 0 },
    x: f32 = 0,
    y: f32 = 0,
    bg: [4]u8 = .{ 255, 255, 255, 255 },
};

const Task = struct {
    task: c.cef_task_t,
    refs: std.atomic.Value(u32) = .init(1),
    cmd: Cmd,
};

fn taskOf(p: anytype) *Task {
    return @alignCast(@fieldParentPtr("task", @as(*c.cef_task_t, @ptrCast(p))));
}

fn taskAddRef(b: [*c]c.cef_base_ref_counted_t) callconv(.c) void {
    _ = taskOf(b).refs.fetchAdd(1, .monotonic);
}
fn taskRelease(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
    const t = taskOf(b);
    if (t.refs.fetchSub(1, .acq_rel) != 1) return 0;
    if (t.cmd.a.len > 0) gpa.free(t.cmd.a);
    if (t.cmd.b.len > 0) gpa.free(t.cmd.b);
    gpa.destroy(t);
    return 1;
}
fn taskOne(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
    return @intFromBool(taskOf(b).refs.load(.acquire) == 1);
}
fn taskAny(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
    return @intFromBool(taskOf(b).refs.load(.acquire) >= 1);
}

fn post(cmd: Cmd) void {
    if (comptime !supported) return;
    const t = gpa.create(Task) catch return;
    t.* = .{ .task = .{ .base = .{ .size = @sizeOf(c.cef_task_t), .add_ref = taskAddRef, .release = taskRelease, .has_one_ref = taskOne, .has_at_least_one_ref = taskAny }, .execute = runTask }, .cmd = cmd };
    _ = f.cef_post_task(c.TID_UI, &t.task);
}

fn dupe(s: []const u8) []u8 {
    return gpa.dupe(u8, s) catch &.{};
}

fn runTask(p: [*c]c.cef_task_t) callconv(.c) void {
    const t = taskOf(p);
    const cmd = &t.cmd;
    const v = cmd.v;
    switch (cmd.op) {
        .create => {
            var wi: c.cef_window_info_t = .{};
            wi.size = @sizeOf(c.cef_window_info_t);
            wi.windowless_rendering_enabled = 1;
            wi.shared_texture_enabled = @intFromBool(v.shared);
            wi.runtime_style = c.CEF_RUNTIME_STYLE_ALLOY;
            var bs: c.cef_browser_settings_t = .{};
            bs.size = @sizeOf(c.cef_browser_settings_t);
            bs.windowless_frame_rate = 60;
            bs.background_color = (@as(u32, 255) << 24) | (@as(u32, cmd.bg[0]) << 16) | (@as(u32, cmd.bg[1]) << 8) | cmd.bg[2];
            var url = str("about:blank");
            defer freeStr(&url);
            // CEF adds its own references to the client.
            _ = f.cef_browser_host_create_browser(&wi, &v.client, &url, &bs, null, null);
            return;
        },
        .decide => {
            const token: u64 = @bitCast(cmd.i[0]);
            const u = v.waits.fetchRemove(token) orelse return;
            if (cmd.i[1] == 0 or v.browser == null) {
                gpa.free(u.value);
                return;
            }
            if (v.allowed) |old| gpa.free(old);
            v.allowed = u.value;
            loadUrl(v, u.value);
            return;
        },
        .intercept => {
            v.intercept = cmd.i[0] != 0;
            return;
        },
        .downloads => {
            setOwned(&v.downloads_dir, if (cmd.a.len > 0) dupe(cmd.a) else null);
            return;
        },
        else => {},
    }
    if (v.browser == null) {
        if (cmd.op == .destroy) {
            v.closing = true;
            return;
        }
        // The browser comes in `on_after_created`: the command waits.
        _ = t.refs.fetchAdd(1, .monotonic);
        v.pending.append(gpa, t) catch {
            _ = t.refs.fetchSub(1, .monotonic);
        };
        return;
    }
    runOn(v, cmd);
}

fn host(v: *View) [*c]c.cef_browser_host_t {
    return v.browser.*.get_host.?(v.browser);
}

/// Runs a command on the browser of `v`, on the UI thread.
fn runOn(v: *View, cmd: *const Cmd) void {
    const b = v.browser;
    switch (cmd.op) {
        .destroy => {
            v.closing = true;
            const h = host(v);
            defer release(h);
            h.*.close_browser.?(h, 1);
        },
        .resize => {
            v.w = @intCast(cmd.i[0]);
            v.h = @intCast(cmd.i[1]);
            const changed = v.zoom != cmd.x;
            v.zoom = cmd.x;
            const h = host(v);
            defer release(h);
            if (changed) h.*.notify_screen_info_changed.?(h);
            h.*.was_resized.?(h);
        },
        .load => {
            v.started = true;
            v.blank_ok = std.mem.eql(u8, cmd.a, "about:blank");
            setOwned(&v.page_url, null);
            loadUrl(v, cmd.a);
        },
        .html => {
            // A page of text: a data URL in base64. CEF has no base URL
            // for it, so the page gets a <base> element first.
            v.started = true;
            v.blank_ok = false;
            var page: std.ArrayListUnmanaged(u8) = .empty;
            defer page.deinit(gpa);
            if (cmd.b.len > 0) {
                page.appendSlice(gpa, "<base href=\"") catch return;
                for (cmd.b) |ch| {
                    if (ch == '"') page.appendSlice(gpa, "&quot;") catch return else page.append(gpa, ch) catch return;
                }
                page.appendSlice(gpa, "\">") catch return;
            }
            page.appendSlice(gpa, cmd.a) catch return;
            const enc = std.base64.standard.Encoder;
            const head = "data:text/html;charset=utf-8;base64,";
            const buf = gpa.alloc(u8, head.len + enc.calcSize(page.items.len)) catch return;
            @memcpy(buf[0..head.len], head);
            _ = enc.encode(buf[head.len..], page.items);
            setOwned(&v.data_url, buf);
            setOwned(&v.page_url, dupe(if (cmd.b.len > 0) cmd.b else "about:blank"));
            loadUrl(v, buf);
        },
        .devtools => {
            const h = host(v);
            defer release(h);
            if (v.devtools_reg == null) v.devtools_reg = h.*.add_dev_tools_message_observer.?(h, share(v, "devtools"));
            if (cmd.a.len == 0) return;
            if (h.*.send_dev_tools_message.?(h, cmd.a.ptr, cmd.a.len) == 0) {
                hub.push(v.id, .devtools_result, "{\"message\":\"the engine did not take the message\"}", @intCast(cmd.i[0]));
            }
        },
        .run => {
            const fr = b.*.get_main_frame.?(b);
            if (fr == null) return;
            defer release(fr);
            var code = str(cmd.a);
            defer freeStr(&code);
            var url = str("");
            defer freeStr(&url);
            fr.*.execute_java_script.?(fr, &code, &url, 0);
        },
        .back => b.*.go_back.?(b),
        .forward => b.*.go_forward.?(b),
        .reload => b.*.reload.?(b),
        .stop => b.*.stop_load.?(b),
        .pointer => pointerOn(v, cmd),
        .scroll => {
            const h = host(v);
            defer release(h);
            var ev: c.cef_mouse_event_t = .{ .x = @intFromFloat(cmd.x), .y = @intFromFloat(cmd.y), .modifiers = flags(modsOf(cmd.i[2])) | v.buttons };
            // The deltas of CEF are pixels, as the point deltas of a
            // trackpad: a step of the widget is 40 pixels, as for the other
            // engines (wk.zig), so a trackpad moves the page 1 pixel for
            // each pixel of the fingers. Down is negative. The fraction of
            // a pixel waits for the next event.
            v.wheel_rest[0] += @as(f32, @floatFromInt(cmd.i[0])) / 1000 * -40;
            v.wheel_rest[1] += @as(f32, @floatFromInt(cmd.i[1])) / 1000 * -40;
            const dx: c_int = @intFromFloat(@trunc(v.wheel_rest[0]));
            const dy: c_int = @intFromFloat(@trunc(v.wheel_rest[1]));
            v.wheel_rest[0] -= @floatFromInt(dx);
            v.wheel_rest[1] -= @floatFromInt(dy);
            if (dx != 0 or dy != 0) h.*.send_mouse_wheel_event.?(h, &ev, dx, dy);
        },
        .key => keyOn(v, cmd),
        .focus => {
            const h = host(v);
            defer release(h);
            h.*.set_focus.?(h, @intCast(cmd.i[0]));
        },
        .create, .decide, .intercept, .downloads => {},
    }
}

fn setOwned(slot: *?[]u8, value: ?[]u8) void {
    if (slot.*) |old| gpa.free(old);
    slot.* = value;
}

/// The URL that `url` gives for `u`: the page of `html` gives its base
/// URL in place of its data URL.
fn shownUrl(v: *View, u: []const u8) []const u8 {
    if (v.data_url) |d| if (std.mem.eql(u8, d, u)) return v.page_url orelse "about:blank";
    return u;
}

fn loadUrl(v: *View, url: []const u8) void {
    const b = v.browser;
    if (b == null) return;
    const fr = b.*.get_main_frame.?(b);
    if (fr == null) return;
    defer release(fr);
    var s = str(url);
    defer freeStr(&s);
    fr.*.load_url.?(fr, &s);
}

fn modsOf(x: i64) Mods {
    return @bitCast(@as(u8, @intCast(x & 0xff)));
}

/// The flags of CEF of the modifiers of ztk.
fn flags(m: Mods) u32 {
    var out: u32 = 0;
    if (m.shift) out |= c.EVENTFLAG_SHIFT_DOWN;
    if (m.lock) out |= c.EVENTFLAG_CAPS_LOCK_ON;
    if (m.control) out |= c.EVENTFLAG_CONTROL_DOWN;
    if (m.alt) out |= c.EVENTFLAG_ALT_DOWN;
    if (m.super) out |= c.EVENTFLAG_COMMAND_DOWN;
    return out;
}

/// The flags of the mouse buttons of CEF: left, middle, right.
const button_flags = [_]u32{ 16, 32, 64 };

fn pointerOn(v: *View, cmd: *const Cmd) void {
    const h = host(v);
    defer release(h);
    const kind: PointerKind = @fromBackingInt(@intCast(@as(u8, @intCast(cmd.i[0]))));
    const button: u8 = @intCast(cmd.i[1]);
    const count: c_int = @intCast(@max(cmd.i[2], 1));
    var ev: c.cef_mouse_event_t = .{ .x = @intFromFloat(cmd.x), .y = @intFromFloat(cmd.y), .modifiers = flags(modsOf(cmd.i[3])) | v.buttons };
    switch (kind) {
        .motion, .enter => h.*.send_mouse_move_event.?(h, &ev, 0),
        .leave => h.*.send_mouse_move_event.?(h, &ev, 1),
        .press, .release => {
            // The buttons of ztk: 1 left, 2 middle, 3 right.
            if (button < 1 or button > 3) return;
            const bt: c.cef_mouse_button_type_t = switch (button) {
                1 => c.MBT_LEFT,
                2 => c.MBT_MIDDLE,
                else => c.MBT_RIGHT,
            };
            const bf = button_flags[button - 1];
            if (kind == .press) v.buttons |= bf else v.buttons &= ~bf;
            ev.modifiers = flags(modsOf(cmd.i[3])) | v.buttons;
            h.*.send_mouse_click_event.?(h, &ev, bt, @intFromBool(kind == .release), count);
        },
    }
}

/// The key code of Windows (the key code of the DOM) of an X keysym.
fn windowsKey(keysym: u32) c_int {
    return switch (keysym) {
        'a'...'z' => @intCast(keysym - 32),
        'A'...'Z', '0'...'9', ' ' => @intCast(keysym),
        0xff08 => 0x08, // BackSpace
        0xff09, 0xfe20 => 0x09, // Tab, ISO_Left_Tab
        0xff0d, 0xff8d => 0x0d, // Return, KP_Enter
        0xff1b => 0x1b, // Escape
        0xff50 => 0x24, // Home
        0xff51 => 0x25, // Left
        0xff52 => 0x26, // Up
        0xff53 => 0x27, // Right
        0xff54 => 0x28, // Down
        0xff55 => 0x21, // Page_Up
        0xff56 => 0x22, // Page_Down
        0xff57 => 0x23, // End
        0xff63 => 0x2d, // Insert
        0xffff => 0x2e, // Delete
        0xffe1, 0xffe2 => 0x10, // Shift
        0xffe3, 0xffe4 => 0x11, // Control
        0xffe9, 0xffea => 0x12, // Alt
        0xffbe...0xffc9 => @intCast(0x70 + (keysym - 0xffbe)), // F1 to F12
        ',' => 0xbc,
        '-' => 0xbd,
        '.' => 0xbe,
        '/' => 0xbf,
        ';' => 0xba,
        '=' => 0xbb,
        '[' => 0xdb,
        '\\' => 0xdc,
        ']' => 0xdd,
        '\'' => 0xde,
        '`' => 0xc0,
        else => 0,
    };
}

fn keyOn(v: *View, cmd: *const Cmd) void {
    const h = host(v);
    defer release(h);
    const press = cmd.i[0] != 0;
    const keysym: u32 = @intCast(cmd.i[1]);
    const mods = flags(modsOf(cmd.i[2]));
    var ev: c.cef_key_event_t = .{};
    ev.size = @sizeOf(c.cef_key_event_t);
    ev.modifiers = mods;
    ev.windows_key_code = windowsKey(keysym);
    ev.native_key_code = @intCast(keysym);
    // macOS: CEF makes an NSEvent of the key, which needs the key code of
    // macOS and the character of NSEvent for a key with no text.
    if (is_mac) {
        ev.native_key_code = 0;
        if (@import("wk.zig").special(keysym)) |sp| {
            ev.native_key_code = sp.code;
            ev.character = sp.char;
            ev.unmodified_character = sp.char;
        }
    }
    ev.type = if (press) c.KEYEVENT_RAWKEYDOWN else c.KEYEVENT_KEYUP;
    h.*.send_key_event.?(h, &ev);
    if (!press) return;
    // The text of the key: one CHAR event for each character.
    const text: []const u8 = switch (keysym) {
        0xff0d, 0xff8d => "\r",
        else => cmd.a,
    };
    const view = std.unicode.Utf8View.init(text) catch return;
    var it = view.iterator();
    while (it.nextCodepoint()) |cp| {
        if (cp > 0xffff) continue;
        var ce: c.cef_key_event_t = .{};
        ce.size = @sizeOf(c.cef_key_event_t);
        ce.type = c.KEYEVENT_CHAR;
        ce.modifiers = mods;
        ce.windows_key_code = @intCast(cp);
        ce.character = @intCast(cp);
        ce.unmodified_character = @intCast(cp);
        h.*.send_key_event.?(h, &ce);
    }
}

// ---- The handlers of a view, on the UI thread ----

fn getRender(p: [*c]c.cef_client_t) callconv(.c) [*c]c.cef_render_handler_t {
    return share(viewOf("client", p), "render");
}
fn getLife(p: [*c]c.cef_client_t) callconv(.c) [*c]c.cef_life_span_handler_t {
    return share(viewOf("client", p), "life");
}
fn getLoad(p: [*c]c.cef_client_t) callconv(.c) [*c]c.cef_load_handler_t {
    return share(viewOf("client", p), "load");
}
fn getDisplay(p: [*c]c.cef_client_t) callconv(.c) [*c]c.cef_display_handler_t {
    return share(viewOf("client", p), "display");
}
fn getRequest(p: [*c]c.cef_client_t) callconv(.c) [*c]c.cef_request_handler_t {
    return share(viewOf("client", p), "request");
}

fn onMessage(p: [*c]c.cef_client_t, _: [*c]c.cef_browser_t, _: [*c]c.cef_frame_t, _: c.cef_process_id_t, msg: [*c]c.cef_process_message_t) callconv(.c) c_int {
    const v = viewOf("client", p);
    const n = utf8Free(gpa, msg.*.get_name.?(msg));
    defer if (n.len > 0) gpa.free(n);
    if (!std.mem.eql(u8, n, "ztk")) return 0;
    const list = msg.*.get_argument_list.?(msg);
    defer release(list);
    const text = utf8Free(gpa, list.*.get_string.?(list, 0));
    defer if (text.len > 0) gpa.free(text);
    hub.push(v.id, .message, text, 0);
    return 1;
}

fn onCreated(p: [*c]c.cef_life_span_handler_t, b: [*c]c.cef_browser_t) callconv(.c) void {
    const v = viewOf("life", p);
    b.*.base.add_ref.?(@ptrCast(b));
    v.browser = b;
    for (v.pending.items) |t| {
        if (!v.closing) runOn(v, &t.cmd);
        _ = taskRelease(@ptrCast(&t.task));
    }
    v.pending.clearAndFree(gpa);
    if (v.closing) runOn(v, &.{ .v = v, .op = .destroy });
}

fn onBeforeClose(p: [*c]c.cef_life_span_handler_t, _: [*c]c.cef_browser_t) callconv(.c) void {
    const v = viewOf("life", p);
    release(v.devtools_reg);
    v.devtools_reg = null;
    // A request that waits for `-request` ends with the browser.
    postIo(v, .{ .token = 0 });
    release(v.browser);
    v.browser = null;
    var it = v.waits.valueIterator();
    while (it.next()) |u| gpa.free(u.*);
    v.waits.deinit(gpa);
    if (v.allowed) |a| gpa.free(a);
    if (v.data_url) |a| gpa.free(a);
    if (v.page_url) |a| gpa.free(a);
    if (v.downloads_dir) |a| gpa.free(a);
    v.downloads_dir = null;
    v.lock();
    gpa.free(v.frame);
    gpa.free(v.page);
    if (comptime is_mac) {
        v.copier.free();
        v.pcopier.free();
    }
    gpa.free(v.popup);
    v.frame = &.{};
    v.page = &.{};
    v.popup = &.{};
    // CEF calls this inside `close_browser`, and calls the client and the
    // handlers after it returns: the view stays until CEF releases them.
    _ = unref(v);
}

/// A popup opens in the same view.
fn onBeforePopup(p: [*c]c.cef_life_span_handler_t, _: [*c]c.cef_browser_t, _: [*c]c.cef_frame_t, _: c_int, target: [*c]const c.cef_string_t, _: [*c]const c.cef_string_t, _: c.cef_window_open_disposition_t, _: c_int, _: [*c]const c.cef_popup_features_t, _: [*c]c.cef_window_info_t, _: [*c][*c]c.cef_client_t, _: [*c]c.cef_browser_settings_t, _: [*c][*c]c.cef_dictionary_value_t, _: [*c]c_int) callconv(.c) c_int {
    const v = viewOf("life", p);
    const u = utf8(gpa, target);
    defer if (u.len > 0) gpa.free(u);
    if (u.len > 0) loadUrl(v, u);
    return 1;
}

fn viewRect(p: [*c]c.cef_render_handler_t, _: [*c]c.cef_browser_t, r: [*c]c.cef_rect_t) callconv(.c) void {
    const v = viewOf("render", p);
    r.* = .{ .x = 0, .y = 0, .width = @max(v.w, 1), .height = @max(v.h, 1) };
}

fn screenInfo(p: [*c]c.cef_render_handler_t, _: [*c]c.cef_browser_t, si: [*c]c.cef_screen_info_t) callconv(.c) c_int {
    const v = viewOf("render", p);
    si.*.device_scale_factor = v.zoom;
    si.*.depth = 24;
    si.*.depth_per_component = 8;
    si.*.rect = .{ .x = 0, .y = 0, .width = @max(v.w, 1), .height = @max(v.h, 1) };
    si.*.available_rect = si.*.rect;
    return 1;
}

fn onPaint(p: [*c]c.cef_render_handler_t, _: [*c]c.cef_browser_t, kind: c.cef_paint_element_type_t, rect_count: usize, rects: [*c]const c.cef_rect_t, buffer: ?*const anyopaque, w: c_int, h: c_int) callconv(.c) void {
    if (w <= 0 or h <= 0) return;
    const v = viewOf("render", p);
    // CEF calls `on_paint` too for a view with shared textures: the
    // pixels go unused once the view has an IOSurface (ztk#2402).
    if (v.shared and @atomicLoad(?*anyopaque, &v.surf, .acquire) != null) return;
    const fw: u32 = @intCast(w);
    const fh: u32 = @intCast(h);
    const n = @as(usize, fw) * fh * 4;
    const src: [*]const u8 = @ptrCast(buffer orelse return);
    v.lock();
    defer v.mutex.unlock();
    if (kind == c.PET_POPUP) {
        if (!keep(&v.popup, src[0..n])) return;
        v.pw = fw;
        v.ph = fh;
        markPopup(v);
    } else if (kind == c.PET_VIEW) {
        if (v.page.len != n or v.fw != fw or rect_count == 0 or rects == null) {
            if (!keep(&v.page, src[0..n])) return;
            v.fw = fw;
            v.fh = fh;
            mark(v, .{ 0, 0, fw, fh });
        } else {
            // Only the dirty rects of CEF: the rest of the page is as before.
            for (rects[0..rect_count]) |r| {
                const x0: u32 = @intCast(std.math.clamp(r.x, 0, w));
                const y0: u32 = @intCast(std.math.clamp(r.y, 0, h));
                const x1: u32 = @intCast(std.math.clamp(r.x +| r.width, 0, w));
                const y1: u32 = @intCast(std.math.clamp(r.y +| r.height, 0, h));
                if (x1 <= x0 or y1 <= y0) continue;
                var y = y0;
                while (y < y1) : (y += 1) {
                    const at = (@as(usize, y) * fw + x0) * 4;
                    const len = @as(usize, x1 - x0) * 4;
                    @memcpy(v.page[at..][0..len], src[at..][0..len]);
                }
                mark(v, .{ x0, y0, x1, y1 });
            }
        }
    } else return;
    compose(v);
}

/// A frame of CEF in an IOSurface (`Options.surface`): the view keeps a
/// reference to it, and the widget shows it as a surface of the system.
/// The pixels stay on the GPU (ztk#2402).
fn onAcceleratedPaint(p: [*c]c.cef_render_handler_t, _: [*c]c.cef_browser_t, kind: c.cef_paint_element_type_t, _: usize, _: [*c]const c.cef_rect_t, info: [*c]const c.cef_accelerated_paint_info_t) callconv(.c) void {
    if (comptime !is_mac) return;
    const v = viewOf("render", p);
    const h = info.*.shared_texture_io_surface orelse return;
    v.lock();
    defer v.mutex.unlock();
    const popup = kind == c.PET_POPUP;
    const cp = if (popup) &v.pcopier else &v.copier;
    const copy = cp.copy(@ptrCast(h)) orelse return;
    (if (popup) &v.psurf else &v.surf).* = copy;
    v.frame_new = true;
    if (!v.frame_sent) {
        v.frame_sent = true;
        hub.push(v.id, .frame, "", 0);
    }
}

/// The surfaces of a view with `Options.surface`: the page, and the popup
/// with its place in logical pixels when one is open. Null before the
/// first frame. Marks the frame as taken.
pub fn surface(v: *View) ?struct { page: *anyopaque, popup: ?*anyopaque, popup_rect: [4]i32 } {
    if (!v.shared) return null;
    v.lock();
    defer v.mutex.unlock();
    v.frame_new = false;
    v.frame_sent = false;
    const page = v.surf orelse return null;
    if (comptime is_mac) {
        v.copier.show(page);
        if (v.psurf) |x| v.pcopier.show(x);
    }
    const r = v.popup_rect;
    return .{ .page = page, .popup = if (v.popup_on) v.psurf else null, .popup_rect = .{ r.x, r.y, r.width, r.height } };
}

/// Adds the part R (x0, y0, x1, y1) of the frame to the part that the
/// next `compose` makes again and the next `takeFrame` gives.
fn mark(v: *View, r: [4]u32) void {
    const d = v.dirty;
    v.dirty = if (d[2] == 0) r else .{ @min(d[0], r[0]), @min(d[1], r[1]), @max(d[2], r[2]), @max(d[3], r[3]) };
}

/// Marks the place of the popup in the frame, in device pixels: its new
/// pixels, or the page under it after a move or a close.
fn markPopup(v: *View) void {
    if (v.pw == 0 or v.ph == 0 or v.fw == 0 or v.fh == 0) return;
    const x0: i64 = @intFromFloat(@round(@as(f32, @floatFromInt(v.popup_rect.x)) * v.zoom));
    const y0: i64 = @intFromFloat(@round(@as(f32, @floatFromInt(v.popup_rect.y)) * v.zoom));
    const lx: u32 = @intCast(std.math.clamp(x0, 0, v.fw));
    const ly: u32 = @intCast(std.math.clamp(y0, 0, v.fh));
    const hx: u32 = @intCast(std.math.clamp(x0 + v.pw, 0, v.fw));
    const hy: u32 = @intCast(std.math.clamp(y0 + v.ph, 0, v.fh));
    if (hx > lx and hy > ly) mark(v, .{ lx, ly, hx, hy });
}

/// Copies a buffer of CEF into `dst`, with a new size when it changed.
fn keep(dst: *[]u8, src: []const u8) bool {
    if (dst.len != src.len) {
        gpa.free(dst.*);
        dst.* = gpa.alloc(u8, src.len) catch {
            dst.* = &.{};
            return false;
        };
    }
    @memcpy(dst.*, src);
    return true;
}

/// Makes the dirty part of the frame again: the page, and the popup over
/// it when one is open. With the lock of the view held.
fn compose(v: *View) void {
    const n = v.page.len;
    if (n == 0) return;
    if (v.frame.len != n) {
        gpa.free(v.frame);
        v.frame = gpa.alloc(u8, n) catch {
            v.frame = &.{};
            return;
        };
        v.dirty = .{ 0, 0, v.fw, v.fh };
    }
    const d = v.dirty;
    if (d[2] <= d[0] or d[3] <= d[1]) return;
    var y = d[1];
    while (y < d[3]) : (y += 1) {
        const at = (@as(usize, y) * v.fw + d[0]) * 4;
        const len = @as(usize, d[2] - d[0]) * 4;
        toRgba(v.frame[at..][0..len], v.page[at..][0..len]);
    }
    if (v.popup_on and v.popup.len == @as(usize, v.pw) * v.ph * 4) {
        // The rectangle of the popup is in logical pixels; its buffer
        // is in device pixels. Only its rows and columns in the dirty part.
        const x0: i64 = @intFromFloat(@round(@as(f32, @floatFromInt(v.popup_rect.x)) * v.zoom));
        const y0: i64 = @intFromFloat(@round(@as(f32, @floatFromInt(v.popup_rect.y)) * v.zoom));
        var row: u32 = 0;
        while (row < v.ph) : (row += 1) {
            const py = y0 + row;
            if (py < d[1] or py >= d[3]) continue;
            const x_lo = @max(x0, @as(i64, d[0]));
            const x_hi = @min(x0 + v.pw, @as(i64, d[2]));
            if (x_hi <= x_lo) continue;
            const s0: usize = (@as(usize, row) * v.pw + @as(usize, @intCast(x_lo - x0))) * 4;
            const d0: usize = (@as(usize, @intCast(py)) * v.fw + @as(usize, @intCast(x_lo))) * 4;
            const len: usize = @intCast((x_hi - x_lo) * 4);
            toRgba(v.frame[d0 .. d0 + len], v.popup[s0 .. s0 + len]);
        }
    }
    v.frame_new = true;
    if (!v.frame_sent) {
        v.frame_sent = true;
        hub.push(v.id, .frame, "", 0);
    }
}

fn onPopupShow(p: [*c]c.cef_render_handler_t, _: [*c]c.cef_browser_t, show: c_int) callconv(.c) void {
    const v = viewOf("render", p);
    v.lock();
    defer v.mutex.unlock();
    // The place of the popup: its pixels at the next paint, or the page
    // under it now that it closes.
    markPopup(v);
    v.popup_on = show != 0;
    if (!v.popup_on) compose(v);
}

fn onPopupSize(p: [*c]c.cef_render_handler_t, _: [*c]c.cef_browser_t, r: [*c]const c.cef_rect_t) callconv(.c) void {
    const v = viewOf("render", p);
    v.lock();
    defer v.mutex.unlock();
    markPopup(v);
    v.popup_rect = r.*;
    markPopup(v);
}

/// The pointer shape of the page, as a CSS name for the widget.
fn onCursor(p: [*c]c.cef_display_handler_t, _: [*c]c.cef_browser_t, _: c.cef_cursor_handle_t, kind: c.cef_cursor_type_t, _: [*c]const c.cef_cursor_info_t) callconv(.c) c_int {
    const v = viewOf("display", p);
    hub.push(v.id, .cursor, cursorName(@intCast(kind)), 0);
    return 1;
}

/// The CSS name of a cursor type of CEF.
fn cursorName(kind: c_int) []const u8 {
    return switch (kind) {
        c.CT_HAND => "pointer",
        c.CT_IBEAM, c.CT_VERTICALTEXT => "text",
        c.CT_CROSS => "crosshair",
        c.CT_WAIT => "wait",
        c.CT_PROGRESS => "progress",
        c.CT_HELP => "help",
        c.CT_MOVE, c.CT_MIDDLEPANNING => "move",
        c.CT_NOTALLOWED, c.CT_NODROP => "not-allowed",
        c.CT_GRAB => "grab",
        c.CT_GRABBING => "grabbing",
        c.CT_EASTWESTRESIZE, c.CT_COLUMNRESIZE => "ew-resize",
        c.CT_NORTHSOUTHRESIZE, c.CT_ROWRESIZE => "ns-resize",
        c.CT_NORTHWESTSOUTHEASTRESIZE => "nwse-resize",
        c.CT_NORTHEASTSOUTHWESTRESIZE => "nesw-resize",
        else => "default",
    };
}

fn onLoadEnd(p: [*c]c.cef_load_handler_t, _: [*c]c.cef_browser_t, fr: [*c]c.cef_frame_t, _: c_int) callconv(.c) void {
    if (fr.*.is_main.?(fr) == 0) return;
    const v = viewOf("load", p);
    const u = utf8Free(gpa, fr.*.get_url.?(fr));
    defer if (u.len > 0) gpa.free(u);
    if (v.started and (v.blank_ok or !std.mem.eql(u8, u, "about:blank"))) hub.push(v.id, .loaded, shownUrl(v, u), 0);
}

fn onTitle(p: [*c]c.cef_display_handler_t, _: [*c]c.cef_browser_t, title: [*c]const c.cef_string_t) callconv(.c) void {
    const v = viewOf("display", p);
    if (!v.started) return;
    const t = utf8(gpa, title);
    defer if (t.len > 0) gpa.free(t);
    // A page with no title gives its URL as the title: the title of a
    // page of `html` is empty, as in the other engines.
    if (v.data_url) |d| if (std.mem.eql(u8, t, d) or std.mem.startsWith(u8, t, "data:text/html")) return hub.push(v.id, .title, "", 0);
    hub.push(v.id, .title, t, 0);
}

fn onAddress(p: [*c]c.cef_display_handler_t, _: [*c]c.cef_browser_t, fr: [*c]c.cef_frame_t, url: [*c]const c.cef_string_t) callconv(.c) void {
    if (fr.*.is_main.?(fr) == 0) return;
    const v = viewOf("display", p);
    if (!v.started) return;
    const u = utf8(gpa, url);
    defer if (u.len > 0) gpa.free(u);
    if (!v.blank_ok and std.mem.eql(u8, u, "about:blank")) return;
    hub.push(v.id, .url, shownUrl(v, u), 0);
}

/// `-navigate`: a navigation of the main frame stops, and goes on when
/// `decide` allows it.
fn onBeforeBrowse(p: [*c]c.cef_request_handler_t, _: [*c]c.cef_browser_t, fr: [*c]c.cef_frame_t, req: [*c]c.cef_request_t, _: c_int, _: c_int) callconv(.c) c_int {
    const v = viewOf("request", p);
    if (!v.intercept or fr.*.is_main.?(fr) == 0) return 0;
    const u = utf8Free(gpa, req.*.get_url.?(req));
    const pass = std.mem.eql(u8, u, "about:blank") or (if (v.allowed) |a| std.mem.eql(u8, a, u) else false) or (if (v.data_url) |d| std.mem.eql(u8, d, u) else false);
    if (pass) {
        gpa.free(u);
        return 0;
    }
    const token = v.next_token;
    v.next_token += 1;
    v.waits.put(gpa, token, u) catch {
        gpa.free(u);
        return 0;
    };
    hub.push(v.id, .navigate, u, token);
    return 1;
}

fn onTerminated(p: [*c]c.cef_request_handler_t, _: [*c]c.cef_browser_t, status: c.cef_termination_status_t, _: c_int, _: [*c]const c.cef_string_t) callconv(.c) void {
    const v = viewOf("request", p);
    hub.push(v.id, .crashed, if (status == c.TS_PROCESS_OOM) "memory" else "crash", 0);
}

// ---- Traffic ----

/// `.w traffic on|off`. A request that starts before `on` has no start
/// time: its times count from `on`.
pub fn setTraffic(v: *View, on: bool) void {
    if (on and !v.traffic.load(.acquire)) v.traffic_t0.store(mac.nowNs(), .release);
    v.traffic.store(on, .release);
}

fn getResource(p: [*c]c.cef_request_handler_t, _: [*c]c.cef_browser_t, _: [*c]c.cef_frame_t, _: [*c]c.cef_request_t, _: c_int, _: c_int, _: [*c]const c.cef_string_t, _: [*c]c_int) callconv(.c) [*c]c.cef_resource_request_handler_t {
    const v = viewOf("request", p);
    if (!v.traffic.load(.acquire) and !v.control.load(.acquire)) return null;
    return share(v, "resource");
}

fn lockTimes(v: *View) void {
    while (!v.times_mu.tryLock()) std.atomic.spinLoopHint();
}

/// Keeps the time `slot` (0 the start, 1 the response) of a request.
fn keepTime(v: *View, req: [*c]c.cef_request_t, slot: usize) void {
    const id = req.*.get_identifier.?(req);
    const now = mac.nowNs();
    lockTimes(v);
    defer v.times_mu.unlock();
    const e = v.times.getOrPut(gpa, id) catch return;
    if (!e.found_existing) e.value_ptr.* = .{ 0, 0 };
    e.value_ptr[slot] = now;
}

fn onResourceStart(p: [*c]c.cef_resource_request_handler_t, _: [*c]c.cef_browser_t, _: [*c]c.cef_frame_t, req: [*c]c.cef_request_t, cb: [*c]c.struct__cef_callback_t) callconv(.c) c.cef_return_value_t {
    const v = viewOf("resource", p);
    keepTime(v, req, 0);
    if (!v.control.load(.acquire)) return @intCast(c.RV_CONTINUE);
    return ask(v, req, cb);
}

// ---- Request control ----

/// A request that waits for the answer of `-request`, with a reference
/// to each struct.
const Ask = struct {
    req: [*c]c.cef_request_t,
    cb: [*c]c.struct__cef_callback_t,
};

/// The answer of `-request` for one request, with texts of the engine.
const Decision = struct {
    token: u64,
    block: bool = false,
    url: []u8 = &.{},
    /// Name and value of each header, each after a byte 0x1f.
    headers: []u8 = &.{},
    /// A response of Tcl in place of the network.
    serve: bool = false,
    status: i32 = 200,
    mime: []u8 = &.{},
    body: []u8 = &.{},

    fn free(d: *Decision) void {
        gpa.free(d.url);
        gpa.free(d.headers);
        gpa.free(d.mime);
        gpa.free(d.body);
    }
};

/// `-request`: on or off. A request that waits when it goes off waits
/// for its answer still.
pub fn setControl(v: *View, on: bool) void {
    v.control.store(on, .release);
}

/// Keeps the request and its callback, and gives the request to Tcl.
fn ask(v: *View, req: [*c]c.cef_request_t, cb: [*c]c.struct__cef_callback_t) c.cef_return_value_t {
    const method = utf8Free(gpa, req.*.get_method.?(req));
    defer gpa.free(method);
    const url = utf8Free(gpa, req.*.get_url.?(req));
    defer gpa.free(url);
    const kind: usize = @intCast(req.*.get_resource_type.?(req));
    const line = std.fmt.allocPrint(gpa, "{d}\x1f{s}\x1f{s}\x1f{s}", .{ req.*.get_identifier.?(req), method, url, if (kind < resource_types.len) resource_types[kind] else "" }) catch return @intCast(c.RV_CONTINUE);
    defer gpa.free(line);
    req.*.base.add_ref.?(@ptrCast(req));
    cb.*.base.add_ref.?(@ptrCast(cb));
    lockTimes(v);
    const token = v.next_ask;
    v.next_ask += 1;
    v.asks.put(gpa, token, .{ .req = req, .cb = cb }) catch {
        v.times_mu.unlock();
        release(req);
        release(cb);
        return @intCast(c.RV_CONTINUE);
    };
    v.times_mu.unlock();
    hub.push(v.id, .resource_ask, line, token);
    return @intCast(c.RV_CONTINUE_ASYNC);
}

/// The answer of Tcl for the request of `token`: the engine copies the
/// texts of `d`.
pub fn decideRequest(v: *View, d: Answer) void {
    var own: Decision = .{ .token = d.token, .block = d.block, .serve = d.serve, .status = d.status };
    own.url = gpa.dupe(u8, d.url) catch &.{};
    own.headers = gpa.dupe(u8, d.headers) catch &.{};
    own.mime = gpa.dupe(u8, d.mime) catch &.{};
    own.body = gpa.dupe(u8, d.body) catch &.{};
    postIo(v, own);
}

/// The answer of `-request`, with texts of the caller.
pub const Answer = @import("engines.zig").Answer;

/// A task on the IO thread of CEF with a decision. The token 0 ends
/// each request that waits.
const IoTask = struct {
    task: c.cef_task_t,
    refs: std.atomic.Value(u32) = .init(1),
    v: *View,
    d: Decision,

    fn of(b: anytype) *IoTask {
        return @alignCast(@fieldParentPtr("task", @as(*c.cef_task_t, @ptrCast(b))));
    }
    fn add(b: [*c]c.cef_base_ref_counted_t) callconv(.c) void {
        _ = of(b).refs.fetchAdd(1, .monotonic);
    }
    fn rel(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
        const t = of(b);
        if (t.refs.fetchSub(1, .acq_rel) != 1) return 0;
        t.d.free();
        _ = unref(t.v);
        gpa.destroy(t);
        return 1;
    }
    fn one(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
        return @intFromBool(of(b).refs.load(.acquire) == 1);
    }
    fn any(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
        return @intFromBool(of(b).refs.load(.acquire) >= 1);
    }
    fn run(p: [*c]c.cef_task_t) callconv(.c) void {
        const t = of(p);
        if (t.d.token == 0) return endAsks(t.v);
        applyDecision(t.v, &t.d);
    }
};

fn postIo(v: *View, d: Decision) void {
    var dd = d;
    const t = gpa.create(IoTask) catch return dd.free();
    _ = v.refs.fetchAdd(1, .monotonic);
    t.* = .{ .task = .{ .base = .{ .size = @sizeOf(c.cef_task_t), .add_ref = IoTask.add, .release = IoTask.rel, .has_one_ref = IoTask.one, .has_at_least_one_ref = IoTask.any }, .execute = IoTask.run }, .v = v, .d = d };
    _ = f.cef_post_task(c.TID_IO, &t.task);
}

/// On the IO thread: blocks, changes, or answers the request, and lets
/// it go on.
fn applyDecision(v: *View, d: *Decision) void {
    lockTimes(v);
    const kv = v.asks.fetchRemove(d.token);
    v.times_mu.unlock();
    const a = (kv orelse return).value;
    defer release(a.req);
    defer release(a.cb);
    if (d.block) return a.cb.*.cancel.?(a.cb);
    const req = a.req;
    if (d.url.len > 0) {
        var u = str(d.url);
        defer freeStr(&u);
        req.*.set_url.?(req, &u);
    }
    var it = std.mem.splitScalar(u8, d.headers, 0x1f);
    while (it.next()) |header| {
        const value = it.next() orelse break;
        if (header.len == 0) continue;
        var n = str(header);
        defer freeStr(&n);
        var val = str(value);
        defer freeStr(&val);
        req.*.set_header_by_name.?(req, &n, &val, 1);
    }
    if (d.serve) {
        const reply: Reply = .{ .status = d.status, .mime = d.mime, .body = d.body };
        lockTimes(v);
        const ok = if (v.served.put(gpa, req.*.get_identifier.?(req), reply)) true else |_| false;
        v.times_mu.unlock();
        // The served map owns the texts now.
        if (ok) {
            d.mime = &.{};
            d.body = &.{};
        }
    }
    a.cb.*.cont.?(a.cb);
}

/// On the IO thread, when the browser closes: each request that waits
/// stops.
fn endAsks(v: *View) void {
    lockTimes(v);
    var asks = v.asks;
    v.asks = .empty;
    v.times_mu.unlock();
    var it = asks.valueIterator();
    while (it.next()) |a| {
        a.cb.*.cancel.?(a.cb);
        release(a.req);
        release(a.cb);
    }
    asks.deinit(gpa);
}

/// A response of Tcl: the status, the MIME type, and the body.
const Reply = struct {
    status: i32,
    mime: []u8,
    body: []u8,

    fn free(r: *Reply) void {
        gpa.free(r.mime);
        gpa.free(r.body);
    }
};

/// The handler of a response of Tcl, for one request.
const Served = struct {
    handler: c.cef_resource_handler_t,
    refs: std.atomic.Value(u32) = .init(1),
    reply: Reply,
    off: usize = 0,

    fn of(b: anytype) *Served {
        return @alignCast(@fieldParentPtr("handler", @as(*c.cef_resource_handler_t, @ptrCast(b))));
    }
    fn add(b: [*c]c.cef_base_ref_counted_t) callconv(.c) void {
        _ = of(b).refs.fetchAdd(1, .monotonic);
    }
    fn rel(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
        const s = of(b);
        if (s.refs.fetchSub(1, .acq_rel) != 1) return 0;
        s.reply.free();
        gpa.destroy(s);
        return 1;
    }
    fn one(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
        return @intFromBool(of(b).refs.load(.acquire) == 1);
    }
    fn any(b: [*c]c.cef_base_ref_counted_t) callconv(.c) c_int {
        return @intFromBool(of(b).refs.load(.acquire) >= 1);
    }
    fn open(_: [*c]c.cef_resource_handler_t, _: [*c]c.cef_request_t, handle: [*c]c_int, _: [*c]c.struct__cef_callback_t) callconv(.c) c_int {
        handle.* = 1;
        return 1;
    }
    fn headers(p: [*c]c.cef_resource_handler_t, resp: [*c]c.cef_response_t, len: [*c]i64, _: [*c]c.cef_string_t) callconv(.c) void {
        const s = of(p);
        resp.*.set_status.?(resp, s.reply.status);
        var m = str(if (s.reply.mime.len > 0) s.reply.mime else "text/plain");
        defer freeStr(&m);
        resp.*.set_mime_type.?(resp, &m);
        len.* = @intCast(s.reply.body.len);
    }
    fn read(p: [*c]c.cef_resource_handler_t, out: ?*anyopaque, want: c_int, got: [*c]c_int, _: [*c]c.cef_resource_read_callback_t) callconv(.c) c_int {
        const s = of(p);
        const n = @min(@as(usize, @intCast(@max(want, 0))), s.reply.body.len - s.off);
        if (n > 0) @memcpy(@as([*]u8, @ptrCast(out.?))[0..n], s.reply.body[s.off..][0..n]);
        s.off += n;
        got.* = @intCast(n);
        return @intFromBool(n > 0);
    }
    fn cancel(_: [*c]c.cef_resource_handler_t) callconv(.c) void {}
};

/// On the IO thread: the handler of a response of Tcl for the request,
/// or none.
fn getServed(p: [*c]c.cef_resource_request_handler_t, _: [*c]c.cef_browser_t, _: [*c]c.cef_frame_t, req: [*c]c.cef_request_t) callconv(.c) [*c]c.cef_resource_handler_t {
    const v = viewOf("resource", p);
    lockTimes(v);
    const kv = v.served.fetchRemove(req.*.get_identifier.?(req));
    v.times_mu.unlock();
    const reply = (kv orelse return null).value;
    const s = gpa.create(Served) catch {
        var r = reply;
        r.free();
        return null;
    };
    s.* = .{ .handler = .{ .base = .{ .size = @sizeOf(c.cef_resource_handler_t), .add_ref = Served.add, .release = Served.rel, .has_one_ref = Served.one, .has_at_least_one_ref = Served.any }, .open = Served.open, .get_response_headers = Served.headers, .read = Served.read, .cancel = Served.cancel }, .reply = reply };
    return &s.handler;
}

fn onResourceResponse(p: [*c]c.cef_resource_request_handler_t, _: [*c]c.cef_browser_t, _: [*c]c.cef_frame_t, req: [*c]c.cef_request_t, _: [*c]c.cef_response_t) callconv(.c) c_int {
    keepTime(viewOf("resource", p), req, 1);
    return 0;
}

/// The names of `cef_resource_type_t`, in its order.
const resource_types = [_][]const u8{ "mainframe", "subframe", "stylesheet", "script", "image", "font", "subresource", "object", "media", "worker", "sharedworker", "prefetch", "favicon", "xhr", "ping", "serviceworker", "cspreport", "plugin", "", "navigationpreload", "navigationpreload" };

/// The end of a request: its fields go to the hub as one message.
fn onResourceEnd(p: [*c]c.cef_resource_request_handler_t, _: [*c]c.cef_browser_t, _: [*c]c.cef_frame_t, req: [*c]c.cef_request_t, resp: [*c]c.cef_response_t, status: c.cef_urlrequest_status_t, bytes: i64) callconv(.c) void {
    const v = viewOf("resource", p);
    const id = req.*.get_identifier.?(req);
    const end = mac.nowNs();
    lockTimes(v);
    const t = if (v.times.fetchRemove(id)) |kv| kv.value else [2]i64{ 0, 0 };
    v.times_mu.unlock();
    const t0 = v.traffic_t0.load(.acquire);
    const method = utf8Free(gpa, req.*.get_method.?(req));
    defer gpa.free(method);
    const url = utf8Free(gpa, req.*.get_url.?(req));
    defer gpa.free(url);
    const kind: usize = @intCast(req.*.get_resource_type.?(req));
    var code: c_int = 0;
    var mime: []u8 = &.{};
    var net_error: c_int = 0;
    if (resp != null) {
        code = resp.*.get_status.?(resp);
        mime = utf8Free(gpa, resp.*.get_mime_type.?(resp));
        net_error = resp.*.get_error.?(resp);
    }
    defer gpa.free(mime);
    var err_buf: [32]u8 = undefined;
    const err: []const u8 = if (status == c.UR_SUCCESS) "" else if (status == c.UR_CANCELED) "canceled" else std.fmt.bufPrint(&err_buf, "net error {d}", .{net_error}) catch "failed";
    const ms = struct {
        fn of(at: i64, from: i64) f64 {
            if (at == 0) return 0;
            return @as(f64, @floatFromInt(@max(at - from, 0))) / std.time.ns_per_ms;
        }
    };
    const line = std.fmt.allocPrint(gpa, "{d}\x1f{s}\x1f{s}\x1f{s}\x1f{d}\x1f{s}\x1f{d}\x1f{d:.3}\x1f{d:.3}\x1f{d:.3}\x1f{s}", .{
        id,                                                          method,          url,
        if (kind < resource_types.len) resource_types[kind] else "", code,            mime,
        @max(bytes, 0),                                              ms.of(t[0], t0), ms.of(t[1], t0),
        ms.of(end, t0),                                              err,
    }) catch return;
    defer gpa.free(line);
    hub.push(v.id, .request, line, 0);
}

// ---- Downloads ----

/// `-downloads`: the folder of the downloads, or empty to block them.
pub fn setDownloads(v: *View, dir: []const u8) void {
    post(.{ .v = v, .op = .downloads, .a = if (dir.len > 0) dupe(dir) else &.{} });
}

fn getDownload(p: [*c]c.cef_client_t) callconv(.c) [*c]c.cef_download_handler_t {
    return share(viewOf("client", p), "download");
}

fn canDownload(p: [*c]c.cef_download_handler_t, _: [*c]c.cef_browser_t, _: [*c]const c.cef_string_t, _: [*c]const c.cef_string_t) callconv(.c) c_int {
    return @intFromBool(viewOf("download", p).downloads_dir != null);
}

/// The file of a download: the last part of the suggested name, in the
/// folder of `-downloads`.
fn onBeforeDownload(p: [*c]c.cef_download_handler_t, _: [*c]c.cef_browser_t, _: [*c]c.cef_download_item_t, suggested: [*c]const c.cef_string_t, cb: [*c]c.cef_before_download_callback_t) callconv(.c) c_int {
    const v = viewOf("download", p);
    const dir = v.downloads_dir orelse return 0;
    const full = utf8(gpa, suggested);
    defer gpa.free(full);
    var base: []const u8 = full;
    if (std.mem.lastIndexOfAny(u8, base, "/\\")) |k| base = base[k + 1 ..];
    if (base.len == 0 or std.mem.eql(u8, base, ".") or std.mem.eql(u8, base, "..")) base = "download";
    const path = std.fs.path.join(gpa, &.{ dir, base }) catch return 0;
    defer gpa.free(path);
    var s = str(path);
    defer freeStr(&s);
    cb.*.cont.?(cb, &s, 0);
    return 1;
}

fn onDownloadUpdated(p: [*c]c.cef_download_handler_t, _: [*c]c.cef_browser_t, item: [*c]c.cef_download_item_t, _: [*c]c.cef_download_item_callback_t) callconv(.c) void {
    const v = viewOf("download", p);
    const url = utf8Free(gpa, item.*.get_url.?(item));
    defer gpa.free(url);
    const file = utf8Free(gpa, item.*.get_full_path.?(item));
    defer gpa.free(file);
    const phase: []const u8 = if (item.*.is_complete.?(item) != 0) "complete" else if (item.*.is_canceled.?(item) != 0) "canceled" else if (item.*.is_interrupted.?(item) != 0) "interrupted" else "progress";
    const line = std.fmt.allocPrint(gpa, "{d}\x1f{s}\x1f{s}\x1f{s}\x1f{d}\x1f{d}\x1f{d}", .{ item.*.get_id.?(item), url, file, phase, @max(item.*.get_received_bytes.?(item), 0), @max(item.*.get_total_bytes.?(item), 0), @max(item.*.get_percent_complete.?(item), 0) }) catch return;
    defer gpa.free(line);
    hub.push(v.id, .download, line, 0);
}

// ---- The DevTools Protocol ----

/// Sends the JSON text `msg`, a call of the DevTools Protocol with the
/// id `id`, to the browser. An empty `msg` only adds the observer of
/// the events.
pub fn devtoolsCall(v: *View, id: u32, msg: []const u8) void {
    post(.{ .v = v, .op = .devtools, .a = if (msg.len > 0) dupe(msg) else &.{}, .i = .{ id, 0, 0, 0, 0, 0 } });
}

/// CEF parses each message, and gives a result or an event below.
fn onDevtoolsMessage(_: [*c]c.cef_dev_tools_message_observer_t, _: [*c]c.cef_browser_t, _: ?*const anyopaque, _: usize) callconv(.c) c_int {
    return 0;
}

fn onDevtoolsResult(p: [*c]c.cef_dev_tools_message_observer_t, _: [*c]c.cef_browser_t, id: c_int, success: c_int, result: ?*const anyopaque, size: usize) callconv(.c) void {
    const v = viewOf("devtools", p);
    const text: []const u8 = if (result) |r| @as([*]const u8, @ptrCast(r))[0..size] else "{}";
    const token = @as(u64, @as(u32, @bitCast(id))) | (@as(u64, @intFromBool(success != 0)) << 32);
    hub.push(v.id, .devtools_result, text, token);
}

fn onDevtoolsEvent(p: [*c]c.cef_dev_tools_message_observer_t, _: [*c]c.cef_browser_t, method: [*c]const c.cef_string_t, params: ?*const anyopaque, size: usize) callconv(.c) void {
    const v = viewOf("devtools", p);
    const event = utf8(gpa, method);
    defer gpa.free(event);
    const body: []const u8 = if (params) |r| @as([*]const u8, @ptrCast(r))[0..size] else "{}";
    const line = std.mem.concat(gpa, u8, &.{ event, "\x1f", body }) catch return;
    defer gpa.free(line);
    hub.push(v.id, .devtools_event, line, 0);
}

/// Premultiplied BGRA to straight RGBA. A block of 16 opaque pixels, the
/// most of a page, swaps its bytes in vectors; the others divide by the
/// alpha one pixel at a time (ztk#2402).
fn toRgba(dst: []u8, src: []const u8) void {
    const block = 64;
    const swap: @Vector(block, i32) = comptime blk: {
        var m: [block]i32 = undefined;
        for (0..block / 4) |p| {
            m[p * 4] = p * 4 + 2;
            m[p * 4 + 1] = p * 4 + 1;
            m[p * 4 + 2] = p * 4;
            m[p * 4 + 3] = p * 4 + 3;
        }
        break :blk m;
    };
    const alphas: @Vector(block / 4, i32) = comptime blk: {
        var m: [block / 4]i32 = undefined;
        for (0..block / 4) |p| m[p] = p * 4 + 3;
        break :blk m;
    };
    var i: usize = 0;
    while (i + block <= src.len) : (i += block) {
        const v: @Vector(block, u8) = src[i..][0..block].*;
        const a = @shuffle(u8, v, undefined, alphas);
        if (!@reduce(.And, a == @as(@Vector(block / 4, u8), @splat(255)))) {
            slowRgba(dst[i..][0..block], src[i..][0..block]);
            continue;
        }
        dst[i..][0..block].* = @shuffle(u8, v, undefined, swap);
    }
    slowRgba(dst[i..src.len], src[i..]);
}

fn slowRgba(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 4) {
        const a = src[i + 3];
        if (a == 255) {
            dst[i] = src[i + 2];
            dst[i + 1] = src[i + 1];
            dst[i + 2] = src[i];
            dst[i + 3] = 255;
        } else if (a == 0) {
            @memset(dst[i..][0..4], 0);
        } else {
            const k: u32 = a;
            dst[i] = @intCast(@min(255, (@as(u32, src[i + 2]) * 255 + k / 2) / k));
            dst[i + 1] = @intCast(@min(255, (@as(u32, src[i + 1]) * 255 + k / 2) / k));
            dst[i + 2] = @intCast(@min(255, (@as(u32, src[i]) * 255 + k / 2) / k));
            dst[i + 3] = a;
        }
    }
}

// ---- The calls of the main thread ----

pub fn destroy(v: *View) void {
    post(.{ .v = v, .op = .destroy });
}

/// The size of the frame in device pixels, and the zoom (the scale of
/// ztk). CEF takes the size in logical pixels and draws `zoom` times
/// larger.
pub fn resize(v: *View, w: u32, h: u32, zoom: f32) void {
    const z = if (zoom > 0) zoom else 1;
    const lw: i64 = @intFromFloat(@max(1, @round(@as(f32, @floatFromInt(w)) / z)));
    const lh: i64 = @intFromFloat(@max(1, @round(@as(f32, @floatFromInt(h)) / z)));
    post(.{ .v = v, .op = .resize, .i = .{ lw, lh, 0, 0, 0, 0 }, .x = z });
}
pub fn load(v: *View, url: []const u8) void {
    post(.{ .v = v, .op = .load, .a = dupe(url) });
}
/// A page of text, with the base URL `base` for its relative links.
pub fn html(v: *View, text: []const u8, base: []const u8) void {
    post(.{ .v = v, .op = .html, .a = dupe(text), .b = if (base.len > 0) dupe(base) else &.{} });
}
pub fn run(v: *View, js: []const u8) void {
    post(.{ .v = v, .op = .run, .a = dupe(js) });
}
pub fn back(v: *View) void {
    post(.{ .v = v, .op = .back });
}
pub fn forward(v: *View) void {
    post(.{ .v = v, .op = .forward });
}
pub fn reload(v: *View) void {
    post(.{ .v = v, .op = .reload });
}
pub fn stop(v: *View) void {
    post(.{ .v = v, .op = .stop });
}
pub fn setIntercept(v: *View, on: bool) void {
    post(.{ .v = v, .op = .intercept, .i = .{ @intFromBool(on), 0, 0, 0, 0, 0 } });
}
/// The inspector of Chromium needs a window of its own: not yet.
pub fn setDevtools(_: *View, _: bool) void {}
pub fn decide(v: *View, token: u64, allow: bool) void {
    post(.{ .v = v, .op = .decide, .i = .{ @bitCast(token), @intFromBool(allow), 0, 0, 0, 0 } });
}
pub fn pointer(v: *View, kind: PointerKind, x: f32, y: f32, button: u8, count: u8, mods: Mods) void {
    post(.{ .v = v, .op = .pointer, .x = x, .y = y, .i = .{ @backingInt(kind), button, count, @as(u8, @bitCast(mods)), 0, 0 } });
}
/// A wheel or a touchpad scroll: `dx`, `dy` in steps of the wheel, down
/// and right positive.
pub fn scroll(v: *View, x: f32, y: f32, dx: f32, dy: f32, mods: Mods) void {
    post(.{ .v = v, .op = .scroll, .x = x, .y = y, .i = .{ @intFromFloat(dx * 1000), @intFromFloat(dy * 1000), @as(u8, @bitCast(mods)), 0, 0, 0 } });
}
pub fn key(v: *View, press: bool, keysym: u32, text: []const u8, mods: Mods) void {
    post(.{ .v = v, .op = .key, .a = dupe(text), .i = .{ @intFromBool(press), keysym, @as(u8, @bitCast(mods)), 0, 0, 0 } });
}
pub fn focus(v: *View, on: bool) void {
    post(.{ .v = v, .op = .focus, .i = .{ @intFromBool(on), 0, 0, 0, 0, 0 } });
}

/// Copies the last frame into `out` when it is new. Gives the size, or
/// null when no new frame exists. When `out` has the size of the frame,
/// only the dirty part changes, and `lastDirty` gives it.
/// Runs the work of CEF on this thread until the view has a new frame of
/// `w` by `h` device pixels, for at most `timeout_ms`, and gives whether
/// it came. A live resize of a macOS window waits so, after the new
/// size: the window then shows the page at that size and not the last
/// frame, as Chrome does in a resize. macOS only, where the UI thread of
/// CEF is the main thread; elsewhere false at once.
pub fn awaitSize(v: *View, w: u32, h: u32, timeout_ms: u32) bool {
    if (!is_mac) return false;
    const end = mac.nowNs() + @as(i64, timeout_ms) * std.time.ns_per_ms;
    while (true) {
        v.lock();
        const ok = v.frame_new and v.fw == w and v.fh == h;
        v.mutex.unlock();
        if (ok) return true;
        if (mac.nowNs() >= end) return false;
        f.cef_do_message_loop_work();
        // The renderer and the GPU process draw on their own: a short
        // sleep between two works.
        var ts: std.c.timespec = .{ .sec = 0, .nsec = 500 * std.time.ns_per_us };
        _ = std.c.nanosleep(&ts, null);
    }
}

pub fn takeFrame(v: *View, out: *std.ArrayListUnmanaged(u8), alloc: std.mem.Allocator) ?[2]u32 {
    v.lock();
    defer v.mutex.unlock();
    v.frame_sent = false;
    if (!v.frame_new) return null;
    v.frame_new = false;
    const d = v.dirty;
    v.dirty = .{ 0, 0, 0, 0 };
    if (out.items.len == v.frame.len and d[2] > 0) {
        const len = @as(usize, d[2] - d[0]) * 4;
        var y = d[1];
        while (y < d[3]) : (y += 1) {
            const at = (@as(usize, y) * v.fw + d[0]) * 4;
            @memcpy(out.items[at..][0..len], v.frame[at..][0..len]);
        }
        v.taken = .{ d[0], d[1], d[2] - d[0], d[3] - d[1] };
    } else {
        out.resize(alloc, v.frame.len) catch return null;
        @memcpy(out.items, v.frame);
        v.taken = null;
    }
    return .{ v.fw, v.fh };
}

/// The part (x, y, w, h) of the frame that the last `takeFrame` changed,
/// or null for all of it.
pub fn lastDirty(v: *View) ?[4]u32 {
    return v.taken;
}

test "cef: premultiplied BGRA to straight RGBA" {
    var out: [12]u8 = undefined;
    toRgba(&out, &.{ 10, 20, 30, 255, 0, 0, 0, 0, 0, 0, 64, 128 });
    try std.testing.expectEqualSlices(u8, &.{ 30, 20, 10, 255, 0, 0, 0, 0, 128, 0, 0, 128 }, &out);
}

test "cef: the vector path of toRgba gives the bytes of the pixel path" {
    // 50 pixels: three blocks of 16 and a tail of 2. The first block is
    // opaque, the second has one pixel with alpha.
    var src: [200]u8 = undefined;
    for (&src, 0..) |*b, k| b.* = @truncate(k *% 37);
    for (0..50) |p| src[p * 4 + 3] = 255;
    src[20 * 4 + 3] = 128;
    src[20 * 4] = 100;
    src[45 * 4 + 3] = 0;
    var fast: [200]u8 = undefined;
    var slow: [200]u8 = undefined;
    toRgba(&fast, &src);
    slowRgba(&slow, &src);
    try std.testing.expectEqualSlices(u8, &slow, &fast);
}

test "cef: the cursor types give CSS names" {
    try std.testing.expectEqualStrings("pointer", cursorName(c.CT_HAND));
    try std.testing.expectEqualStrings("text", cursorName(c.CT_IBEAM));
    try std.testing.expectEqualStrings("ew-resize", cursorName(c.CT_COLUMNRESIZE));
    try std.testing.expectEqualStrings("default", cursorName(c.CT_POINTER));
}

test "cef: the key codes of the keysyms" {
    try std.testing.expectEqual(@as(c_int, 'A'), windowsKey('a'));
    try std.testing.expectEqual(@as(c_int, 0x0d), windowsKey(0xff0d));
    try std.testing.expectEqual(@as(c_int, 0x7b), windowsKey(0xffc9));
    try std.testing.expectEqual(@as(c_int, 0), windowsKey(0x1234));
}
