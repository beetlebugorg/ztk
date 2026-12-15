//! The class `ztk::webview`: the web view of the system in a widget,
//! with a bridge of calls and events between Tcl and the JavaScript of
//! the page (ztk#1809, docs/reference/ztk-webview.tcl).
//!
//! The engine of the platform (`engine` below) makes the view at the
//! first paint of the widget, so a widget that never shows starts no
//! web process. An engine that draws offscreen (WebKitGTK) sends frames;
//! the widget keeps the last frame in its own RGBA buffer and draws it
//! as an image of the image page. The frame has the size of the content
//! box in device pixels. Where the renderer draws external images
//! (`Platform.VTable.external_images`, `text/external.zig`), the frame is
//! an external image with a texture of its own, up to `ext_max_side` on a
//! side, and a new frame moves only the part that changed. Elsewhere the
//! frame goes in the image page, up to the size that the page holds in
//! one piece (`max_side`); a larger widget gets a frame at a smaller scale.
//! On the headless backend, and with no engine in the build, the widget
//! is a placeholder: a box with the URL.
//!
//! The bridge script (`bridge.js`) puts the object `ztk` in each page.
//! Each message of the page is one JSON text that `hub.zig` gives to the
//! drain hook of the app, on the main thread:
//!
//!   - `ztk.call(NAME, ...)` runs the command of `bind NAME` with the
//!     arguments as Tcl values (`ztcl.json.build.parse` with null as the
//!     empty string) and answers with `ztk._r(ID, OK, VALUE, CODE)`.
//!   - `ztk.emit(EVENT, DATA)` runs the command of `on EVENT`.
//!   - The answer of `eval` and `call` (`ztk._x`, `ztk._f`) ends the wait
//!     of its request: the request keeps the string of the value.
//!
//! A request with no `-command` runs the events of the app until its
//! answer comes, its time ends, or the widget is destroyed. The app owes
//! an answer while a request waits (`App.inbox_owed`), so a headless run
//! does not end before it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const anim = @import("../anim.zig");
const bind = @import("../bind.zig");
const focus_mod = @import("../focus.zig");
const App = @import("../app.zig").App;
const hub = @import("hub.zig");
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;

/// The engines: the web view of the system, and Chromium (ztk#1871).
const engine = @import("engines.zig");

const bridge_js: [:0]const u8 = @embedFile("bridge.js");

/// The largest side of a frame in device pixels: the image page holds
/// a frame of this size in one piece.
const max_side: f32 = 1020;

/// The largest side of a frame that is an external image: a texture of
/// 8192 texels on a side works on each GPU of the renderers.
const ext_max_side: f32 = 8192;

/// The id of the external image of the next view; 0 is no image.
var next_ext: u32 = 0;

fn newExtId() u32 {
    next_ext = if (next_ext >= @import("../text/external.zig").max_id) 1 else next_ext + 1;
    return next_ext;
}

pub const specs = [_]Spec{
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#ffffff", .from_style = true, .style_prop = .background },
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0", .from_style = true, .style_prop = .border_width },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-devtools", .db_name = "devtools", .db_class = "Devtools", .type = .boolean, .default = "0" },
    .{ .name = "-downloads", .db_name = "downloads", .db_class = "Downloads", .type = .string, .allow_empty = true },
    .{ .name = "-engine", .db_name = "engine", .db_class = "Engine", .type = .string, .default = "system" },
    .{ .name = "-height", .db_name = "height", .db_class = "Height", .type = .pixels, .default = "300" },
    .{ .name = "-html", .db_name = "html", .db_class = "Html", .type = .string, .allow_empty = true },
    .{ .name = "-navigate", .db_name = "navigate", .db_class = "Command", .type = .script, .allow_empty = true },
    .{ .name = "-request", .db_name = "request", .db_class = "Command", .type = .script, .allow_empty = true },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "flat", .from_style = true },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .default = "1", .allow_empty = true },
    .{ .name = "-url", .db_name = "url", .db_class = "Url", .type = .string, .allow_empty = true },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .pixels, .default = "400" },
};

const subcommands = [_][]const u8{ "back", "bind", "call", "cookies", "devtools", "emit", "engine", "eval", "forward", "html", "load", "on", "reload", "stop", "title", "traffic", "url" };

pub const class: widget.Class = .{
    .command = "ztk::webview",
    .tk_class = "Webview",
    .role = "document",
    .focusable = true,
    .wants_text = wantsText,
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .teardown = teardown,
    .created = created,
    .configured = configured,
    .measure = measure,
    .paint = paintView,
    .subcommand = subcommand,
    .extra_subcommands = &subcommands,
    .event = onEvent,
    .cursor = pageCursor,
};

/// The pointer shape that the page asks for: a hand over a link, a
/// caret over text. A `-cursor` of the widget comes first.
fn pageCursor(w: *const Widget) ?@import("../platform/platform.zig").Cursor {
    if (options.maybe(w, "-cursor")) |slot| if (slot.text.len > 0) return null;
    return data(w).cursor;
}

/// A request of `eval` or `call` that waits for its answer.
const Request = struct {
    id: u32,
    /// The command prefixes of `-command` and `-errorcommand`, or empty.
    command: []u8 = &.{},
    errcommand: []u8 = &.{},
    /// `-command` and `-errorcommand` when each is a command value of
    /// ztcl (ztcl#2395), held (ztk#2247).
    held: [2]?Value = .{ null, null },
    /// True while a call with no `-command` waits in `wait`.
    sync: bool = false,
    /// True while the app owes the answer (`App.inbox_owed`).
    owed: bool = true,
    done: bool = false,
    ok: bool = false,
    /// The string of the value, or the message of the error.
    value: []u8 = &.{},
    /// A call of the DevTools Protocol: its error has the code
    /// ZTK WEBVIEW DEVTOOLS.
    devtools: bool = false,
};

const Data = struct {
    id: u32 = 0,
    /// The pointer shape that the page asks for.
    cursor: ?@import("../platform/platform.zig").Cursor = null,
    view: ?engine.View = null,
    /// The engine of the view: `-engine` at the create, or the system
    /// when Chromium does not open.
    kind: engine.Kind = .system,
    /// Why Chromium does not run, when `-engine chromium` asked for it.
    fallback: []const u8 = "",
    /// True when the widget shows the placeholder: no engine runs.
    placeholder: bool = false,
    /// The engine draws into a surface of the system (ztk#2402).
    surface: bool = false,
    /// `.w traffic on`: each request of the page gives <<WebviewRequest>>.
    traffic: bool = false,
    /// The URL and the title that the engine gave last.
    url: std.ArrayListUnmanaged(u8) = .empty,
    title: std.ArrayListUnmanaged(u8) = .empty,
    /// The last frame in straight RGBA.
    pixels: std.ArrayListUnmanaged(u8) = .empty,
    pw: u32 = 0,
    ph: u32 = 0,
    version: u32 = 0,
    /// The id of the external image of the frame, or 0.
    ext: u32 = 0,
    /// The size and the zoom that the engine has.
    sent: [3]f32 = .{ 0, 0, 0 },
    /// The device pixels in a logical pixel at the last paint.
    scale: f32 = 1,
    /// The commands of `bind`: the first byte is `j` for `-json` and `s`
    /// for strings, then the command. One map type for `binds` and `ons`
    /// keeps the code of the widget small.
    binds: std.StringArrayHashMapUnmanaged([]u8) = .empty,
    ons: std.StringArrayHashMapUnmanaged([]u8) = .empty,
    /// `.w devtools on EVENT SCRIPT`: the script of each event of the
    /// DevTools Protocol.
    devtools_ons: std.StringArrayHashMapUnmanaged([]u8) = .empty,
    /// The commands of `bind` ("b" and the name) and `on` ("o" and the
    /// name) that are command values of ztcl (ztcl#2395), held: their
    /// text alone does not name the command (ztk#2247). Owned keys.
    held: std.StringArrayHashMapUnmanaged(Value) = .empty,
    requests: std.ArrayListUnmanaged(*Request) = .empty,
    next_request: u32 = 1,
    /// The time of `created`, for ZTK_WEBVIEW_STATS.
    created_us: i64 = 0,
    /// Set by `teardown`: a wait ends with `ZTK WEBVIEW DESTROYED`.
    gone: bool = false,
    /// A field of the page has the focus (`hub.Kind.editing`): the soft
    /// keyboard shows while the widget has the focus too.
    editing: bool = false,
};

/// A line of ZTK_WEBVIEW_STATS on standard error. An app of iOS stops
/// at `std.debug.print`, so Apple systems write the line with `write`.
/// A wasm build has no standard error, and no web engine either.
fn stats(comptime fmt: []const u8, args: anytype) void {
    if (comptime builtin.cpu.arch.isWasm()) return;
    if (comptime builtin.os.tag.isDarwin()) {
        var buf: [128]u8 = undefined;
        const line = std.fmt.bufPrint(&buf, fmt, args) catch return;
        _ = std.c.write(2, line.ptr, line.len);
    } else std.debug.print(fmt, args);
}

fn wantsText(w: *const Widget) bool {
    const d = data(w);
    return d.view != null and d.editing;
}

fn data(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

fn text(w: *const Widget, comptime name: []const u8) []const u8 {
    return options.get(w, name).text;
}

fn optBool(w: *const Widget, comptime name: []const u8) bool {
    return switch (options.get(w, name).value) {
        .boolean => |b| b,
        .int => |n| n != 0,
        else => false,
    };
}

fn optPixels(w: *const Widget, comptime name: []const u8, default: i32) i32 {
    return switch (options.get(w, name).value) {
        .pixels => |p| p,
        .int => |n| @intCast(std.math.clamp(n, 0, 1 << 20)),
        else => default,
    };
}

/// The widgets of the views, by the id of the hub. Only the main thread
/// reads it.
var live: std.ArrayListUnmanaged(*Widget) = .empty;

fn init(w: *Widget) anyerror!void {
    const app = w.app;
    const d = try app.gpa.create(Data);
    errdefer app.gpa.destroy(d);
    // No engine until `created` checks the grant.
    d.* = .{ .placeholder = true, .gone = true };
    d.id = try hub.register(app);
    w.data = d;
    try live.append(app.gpa, w);
    app.inbox_drain = drain;
    if (comptime engine.places) app.webview_frame = placeAll;
}

extern "kernel32" fn GetEnvironmentVariableA(name: [*:0]const u8, buf: [*]u8, size: u32) callconv(.winapi) u32;

fn envOn(comptime name: [:0]const u8) bool {
    if (comptime builtin.cpu.arch.isWasm()) return false;
    if (comptime builtin.os.tag == .windows) {
        var buf: [2]u8 = undefined;
        return GetEnvironmentVariableA(name, &buf, buf.len) == 1 and buf[0] == '1';
    }
    const v = std.c.getenv(name) orelse return false;
    return std.mem.eql(u8, std.mem.span(v), "1");
}

/// The longest wait of a step of a live resize for the page at the new
/// size: about three frames at 60 Hz.
const live_wait_ms = 50;

/// Takes the new frame of the engine, when it has one.
fn takeNewFrame(w: *Widget, d: *Data, v: engine.View) bool {
    const app = w.app;
    const size = engine.takeFrame(v, &d.pixels, app.gpa) orelse return false;
    if (d.version == 0 and envOn("ZTK_WEBVIEW_STATS")) stats("ztk::webview: first frame {d}x{d} at {d} ms\n", .{ size[0], size[1], @divTrunc(app.platform.nowUs() - d.created_us, 1000) });
    d.pw = size[0];
    d.ph = size[1];
    d.version +%= 1;
    if (externalImages(w)) giveFrame(w, d, engine.lastDirty(v));
    return true;
}

fn externalImages(w: *const Widget) bool {
    return w.app.platform.vtable.external_images;
}

/// Gives a new frame to the external image of the view: the part that
/// changed, or all of it (`text/external.zig`).
fn giveFrame(w: *Widget, d: *Data, dirty: ?[4]u32) void {
    const gpa = w.app.gpa;
    const ext = &w.app.atlas.ext;
    if (d.pw > @import("../text/external.zig").max_side or d.ph > @import("../text/external.zig").max_side) return;
    if (d.ext == 0) d.ext = newExtId();
    ext.set(gpa, d.ext, d.pw, d.ph, d.pixels.items) catch return;
    ext.mark(gpa, d.ext, dirty orelse .{ 0, 0, d.pw, d.ph }) catch {};
}

fn deinit(w: *Widget) void {
    const d = data(w);
    const gpa = w.app.gpa;
    d.url.deinit(gpa);
    d.title.deinit(gpa);
    if (d.ext != 0) w.app.atlas.ext.drop(gpa, d.ext) catch {};
    d.pixels.deinit(gpa);
    freeMap(gpa, &d.binds);
    freeMap(gpa, &d.ons);
    freeMap(gpa, &d.devtools_ons);
    for (d.held.keys(), d.held.values()) |k, v| {
        gpa.free(k);
        w.app.it.release(v);
    }
    d.held.deinit(gpa);
    for (d.requests.items) |r| freeRequest(w.app, r);
    d.requests.deinit(gpa);
    gpa.destroy(d);
    w.data = null;
}

fn freeMap(gpa: std.mem.Allocator, map: *std.StringArrayHashMapUnmanaged([]u8)) void {
    var i = map.iterator();
    while (i.next()) |e| {
        gpa.free(e.key_ptr.*);
        gpa.free(e.value_ptr.*);
    }
    map.deinit(gpa);
}

fn freeRequest(app: *App, r: *Request) void {
    for (r.held) |h| if (h) |v| app.it.release(v);
    app.gpa.free(r.command);
    app.gpa.free(r.errcommand);
    app.gpa.free(r.value);
    app.gpa.destroy(r);
}

fn teardown(w: *Widget) void {
    const d = data(w);
    d.gone = true;
    if (d.view != null and envOn("ZTK_WEBVIEW_STATS")) stats("ztk::webview: {d} frames in {d} ms\n", .{ d.version, @divTrunc(w.app.platform.nowUs() - d.created_us, 1000) });
    if (d.view) |v| {
        engine.destroy(v);
        w.app.inbox_sources -|= 1;
    }
    d.view = null;
    hub.unregister(d.id);
    for (live.items, 0..) |x, i| if (x == w) {
        _ = live.swapRemove(i);
        break;
    };
    // The list is on the allocator of the app: an app that ends keeps no block of it.
    if (live.items.len == 0) {
        live.deinit(w.app.gpa);
        live = .empty;
    }
    // The requests that wait in `wait` end there; the others owe nothing now.
    var i: usize = 0;
    while (i < d.requests.items.len) {
        const r = d.requests.items[i];
        if (r.owed) w.app.inbox_owed -|= 1;
        r.owed = false;
        if (r.sync) {
            r.done = true;
            i += 1;
        } else {
            freeRequest(w.app, r);
            _ = d.requests.orderedRemove(i);
        }
    }
}

fn created(w: *Widget) ztcl.Error!void {
    const d = data(w);
    const app = w.app;
    if (!app.webview_allowed) return app.it.failCode("ZTK WEBVIEW GRANT", "ztk::webview: the web view needs a grant of the embedder (ztk --allow webview)", .{});
    // `-engine chromium` and `-engine webkit` fall back to the web view of
    // the system, and `.w engine -reason` gives the reason (ztk#1871,
    // ztk#2033).
    const want = engine.wantOf(text(w, "-engine")) orelse return app.it.failCode("ZTK WEBVIEW ENGINE", "ztk::webview: bad engine \"{s}\": must be system, chromium, or webkit", .{text(w, "-engine")});
    if (want == .chromium and !app.chromium_allowed) d.fallback = "the Chromium engine needs a grant of the embedder (ztk --allow chromium)";
    if (want == .webkit and !engine.system_is_webkit) d.fallback = engine.no_webkit;
    // The headless backend shows the placeholder, unless a test asks for
    // the engine (tests/webview.sh).
    const headless = std.mem.eql(u8, app.platform.vtable.name, "headless");
    if (!headless or envOn("ZTK_WEBVIEW_ENGINE")) {
        d.kind = .system;
        if (want == .chromium and app.chromium_allowed) {
            if (engine.open(.chromium, app.io)) |_| {
                d.kind = .chromium;
                @import("../bundle/getjob.zig").autoUpdate(app);
            } else |_| {
                d.fallback = engine.reason(.chromium);
            }
        }
        if (d.kind == .system) engine.open(.system, app.io) catch return app.it.failCode("ZTK WEBVIEW UNAVAILABLE", "ztk::webview: {s}", .{engine.reason(.system)});
        d.placeholder = false;
    }
    d.gone = false;
    d.created_us = app.platform.nowUs();
    if (d.placeholder) {
        const u = if (text(w, "-url").len > 0) text(w, "-url") else if (text(w, "-html").len > 0) "about:blank" else "";
        try setText(w.app, &d.url, u);
    }
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    const d = data(w);
    for (changed) |i| {
        const n = w.class.specs[i].name;
        if (std.mem.eql(u8, n, "-width") or std.mem.eql(u8, n, "-height")) w.invalidate(.{ .measure = true, .layout = true });
        if (d.view) |v| {
            if (std.mem.eql(u8, n, "-url") and text(w, "-url").len > 0) engine.load(v, text(w, "-url"));
            if (std.mem.eql(u8, n, "-html") and text(w, "-html").len > 0) engine.html(v, text(w, "-html"), "");
            if (std.mem.eql(u8, n, "-navigate")) engine.setIntercept(v, text(w, "-navigate").len > 0);
            if (std.mem.eql(u8, n, "-devtools")) engine.setDevtools(v, optBool(w, "-devtools"));
            if (std.mem.eql(u8, n, "-request")) _ = engine.setControl(v, text(w, "-request").len > 0);
            if (std.mem.eql(u8, n, "-downloads")) _ = engine.setDownloads(v, text(w, "-downloads"));
        } else if (d.placeholder and (std.mem.eql(u8, n, "-url") or std.mem.eql(u8, n, "-html"))) {
            try setText(w.app, &d.url, if (std.mem.eql(u8, n, "-url")) text(w, "-url") else "about:blank");
            w.invalidate(.{});
        }
    }
}

fn setText(app: *App, list: *std.ArrayListUnmanaged(u8), s: []const u8) ztcl.Error!void {
    list.clearRetainingCapacity();
    list.appendSlice(app.gpa, s) catch return error.OutOfMemory;
}

/// Makes the view of the engine, at the first paint or at the first
/// call that needs it. Gives null for the placeholder.
fn ensureView(w: *Widget) ?engine.View {
    const d = data(w);
    if (d.view) |v| return v;
    if (d.placeholder or d.gone) return null;
    const st = &w.style;
    const v = engine.create(d.kind, d.id, .{ .bridge = bridge_js, .devtools = optBool(w, "-devtools"), .intercept = text(w, "-navigate").len > 0, .background = pageBackground(st.background), .surface = w.app.platform.vtable.native_surfaces }) catch return null;
    d.view = v;
    w.app.inbox_sources += 1;
    if (text(w, "-request").len > 0) _ = engine.setControl(v, true);
    if (text(w, "-downloads").len > 0) _ = engine.setDownloads(v, text(w, "-downloads"));
    if (text(w, "-url").len > 0) {
        engine.load(v, text(w, "-url"));
    } else if (text(w, "-html").len > 0) {
        engine.html(v, text(w, "-html"), "");
    }
    return v;
}

/// The color of a page with no background of its own: the background of
/// the widget over white. A theme can give the widget a transparent
/// background, and a page of Chrome with no background is white
/// (ztk#2384).
pub fn pageBackground(c: geom.Color) [4]u8 {
    const blend = struct {
        fn of(x: u8, a: u8) u8 {
            return @intCast((@as(u32, x) * a + 255 * (255 - @as(u32, a)) + 127) / 255);
        }
    };
    return .{ blend.of(c.r, c.a), blend.of(c.g, c.a), blend.of(c.b, c.a), 255 };
}

test "a transparent background of the widget gives a white page" {
    try std.testing.expectEqual([4]u8{ 255, 255, 255, 255 }, pageBackground(.{ .r = 0, .g = 0, .b = 0, .a = 0 }));
    try std.testing.expectEqual([4]u8{ 10, 20, 30, 255 }, pageBackground(.{ .r = 10, .g = 20, .b = 30 }));
    try std.testing.expectEqual([4]u8{ 128, 128, 128, 255 }, pageBackground(.{ .r = 0, .g = 0, .b = 0, .a = 127 }));
}

fn measure(w: *Widget) geom.Size {
    w.app.ensureStyle(w);
    const ins = paint.insets(&w.style);
    return .{ .w = num.add(optPixels(w, "-width", 400), ins.horizontal()), .h = num.add(optPixels(w, "-height", 300), ins.vertical()) };
}

fn paintView(w: *Widget, b: *scene.Builder) anyerror!void {
    const d = data(w);
    const st = anim.shown(w.app, w);
    try paint.box(w, b, st);
    const r = paint.contentRect(w, st);
    if (r.w <= 0 or r.h <= 0) return;
    if (d.placeholder) {
        const label = if (d.url.items.len > 0) d.url.items else "web view";
        return paint.label(w, b, r, label, st, .center, .center);
    }
    if (ensureView(w)) |v| {
        const lw: f32 = @floatFromInt(r.w);
        const lh: f32 = @floatFromInt(r.h);
        const side = if (externalImages(w)) ext_max_side else max_side;
        const zoom = @min(b.scale, @min(side / lw, side / lh));
        const size = [3]f32{ @round(lw * zoom), @round(lh * zoom), zoom };
        if (!std.mem.eql(f32, &size, &d.sent)) {
            d.sent = size;
            d.scale = b.scale;
            engine.resize(v, @intFromFloat(size[0]), @intFromFloat(size[1]), zoom);
            // In a live resize of the window the system shows this frame
            // with the new size of the window: wait a little for the page
            // at that size, so no step shows the last frame and then the
            // new one.
            if (w.app.live_resizing) {
                const t0 = w.app.platform.nowUs();
                const came = engine.awaitSize(v, @intFromFloat(size[0]), @intFromFloat(size[1]), live_wait_ms);
                if (came) _ = takeNewFrame(w, d, v);
                if (envOn("ZTK_WEBVIEW_STATS")) stats("ztk::webview: live resize {s} after {d} us\n", .{ if (came) "exact" else "held", w.app.platform.nowUs() - t0 });
            }
        }
    }
    if (d.view) |v| if (engine.surface(v)) |sf| {
        d.surface = true;
        try b.surface(r, sf.page);
        if (sf.popup) |pop| {
            const pr = sf.popup_rect;
            const pb: geom.Rect = .{ .x = r.x + pr[0], .y = r.y + pr[1], .w = pr[2], .h = pr[3] };
            b.pushClip(r);
            defer b.popClip();
            try b.surface(pb, pop);
        }
        return;
    };
    if (d.pw == 0 or d.ph == 0 or d.pixels.items.len < @as(usize, d.pw) * d.ph * 4) return;
    // While the engine draws a frame of a new size, as in a drag of the
    // window edge, the last frame keeps its own size at the top left of
    // the widget, cut to the widget. A stretch of it to the new size, and
    // then a snap when the new frame comes, flickered at each step.
    const zoom = if (d.sent[2] > 0) d.sent[2] else b.scale;
    const exact = @as(f32, @floatFromInt(d.pw)) == d.sent[0] and @as(f32, @floatFromInt(d.ph)) == d.sent[1];
    const fr: geom.Rect = if (exact) r else .{
        .x = r.x,
        .y = r.y,
        .w = @intFromFloat(@round(@as(f32, @floatFromInt(d.pw)) / zoom)),
        .h = @intFromFloat(@round(@as(f32, @floatFromInt(d.ph)) / zoom)),
    };
    if (!exact) {
        // The part that the last frame does not cover gets the color of
        // the most common color of the frame, most often the background of
        // the page. A bar at an edge of the page does not grow.
        const px = edgeColor(d.pixels.items, d.pw, d.ph);
        try b.box(r, .{ .fill = .{ .r = px[0], .g = px[1], .b = px[2] } });
        b.pushClip(r);
    }
    defer if (!exact) b.popClip();
    if (d.ext != 0 and externalImages(w)) return b.external(fr, d.ext, d.pw, d.ph, st.opacity);
    const key = std.hash.Wyhash.hash(0x77656276, std.mem.asBytes(&[2]u32{ d.id, d.version }));
    _ = try b.imageTiles(&w.app.atlas, .{ .key = key, .width = d.pw, .height = d.ph, .rgba = d.pixels.items }, b.deviceRect(fr), st.opacity, false);
}

/// The most common color of 64 samples, a grid of 8 by 8 over an RGBA
/// frame of `w` by `h`. The background of a page covers most of it, and a
/// bar at one edge takes one column of the grid. A tie keeps the first.
fn edgeColor(px: []const u8, w: u32, h: u32) [3]u8 {
    var cols: [64][3]u8 = undefined;
    for (0..8) |j| for (0..8) |i| {
        const x = @as(usize, w - 1) * i / 7;
        const y = @as(usize, h - 1) * j / 7;
        cols[j * 8 + i] = px[(y * w + x) * 4 ..][0..3].*;
    };
    var best: usize = 0;
    var best_n: usize = 0;
    for (cols, 0..) |c, i| {
        var n: usize = 0;
        for (cols) |o| {
            if (std.mem.eql(u8, &c, &o)) n += 1;
        }
        if (n > best_n) {
            best = i;
            best_n = n;
        }
    }
    return cols[best];
}

test "webview: the fill color is the most common one, not a bar at the edge" {
    // A white frame of 40 by 30 with a blue bar of 2 columns at the right.
    var f: [40 * 30 * 4]u8 = @splat(255);
    for (0..30) |y| for (38..40) |x| {
        f[(y * 40 + x) * 4 ..][0..3].* = .{ 0, 0, 255 };
    };
    try std.testing.expectEqual([3]u8{ 255, 255, 255 }, edgeColor(&f, 40, 30));
}

/// The place of a view of an engine that shows the page in an element of
/// its own (the iframe of `web.zig`): the id, the content box in the
/// window of ".", and the part of it that the parents show (x, y, w, h).
/// The engine draws no frame, so this comes from the geometry: the
/// widget asks for no paint when a parent moves it.
pub const Place = [9]i32;

/// The places of the views of `app` with a page, in `out`. A view of a
/// widget that is not viewable gets a part of 0 by 0, so its element hides.
pub fn places(app: *App, out: []Place) usize {
    var n: usize = 0;
    for (live.items) |w| {
        if (n == out.len) break;
        if (w.app != app or !w.alive()) continue;
        const d = data(w);
        if (d.view == null) continue;
        out[n] = placeOf(w, d.id);
        n += 1;
    }
    return n;
}

/// The frame hook of an engine with a window of its own: the place of
/// each view of `app`.
fn placeAll(app: *App) void {
    for (live.items) |w| {
        if (w.app != app or !w.alive()) continue;
        const d = data(w);
        const v = d.view orelse continue;
        const p = placeOf(w, d.id);
        engine.place(v, p[1..9].*, d.scale);
    }
}

fn placeOf(w: *Widget, id: u32) Place {
    const app = w.app;
    const r = paint.contentRect(w, &w.style);
    var x: i32 = r.x;
    var y: i32 = r.y;
    // The part that each parent shows, in the coordinates of the widget
    // and then of each parent in turn.
    var clip = r;
    var shown = true;
    var p: *Widget = w;
    while (true) {
        if (!p.mapped) shown = false;
        clip = clip.intersect(.{ .x = 0, .y = 0, .w = p.geom.w, .h = p.geom.h });
        if (p.isToplevel()) {
            if (app.wmOf(p).withdrawn) shown = false;
            if (app.winOf(p)) |win| if (app.window != win) {
                x +|= win.pos.x;
                y +|= win.pos.y;
                clip.x +|= win.pos.x;
                clip.y +|= win.pos.y;
            };
            break;
        }
        x +|= p.geom.x;
        y +|= p.geom.y;
        clip.x +|= p.geom.x;
        clip.y +|= p.geom.y;
        p = p.parent orelse {
            shown = false;
            break;
        };
    }
    if (!shown or clip.w <= 0 or clip.h <= 0) clip = .{ .x = x, .y = y, .w = 0, .h = 0 };
    return .{ @intCast(id), x, y, r.w, r.h, clip.x, clip.y, clip.w, clip.h };
}

// ---- Input ----

fn engineMods(m: event.Mods) engine.Mods {
    return .{ .shift = m.shift, .lock = m.lock, .control = m.control, .alt = m.mod1, .super = m.mod4 };
}

fn onEvent(w: *Widget, ev: *const bind.WidgetEvent) void {
    if (!w.alive()) return;
    const d = data(w);
    const v = d.view orelse return;
    const r = paint.contentRect(w, &w.style);
    const x: f32 = @floatFromInt(ev.x - r.x);
    const y: f32 = @floatFromInt(ev.y - r.y);
    const m = engineMods(ev.mods);
    switch (ev.type) {
        .motion => engine.pointer(v, .motion, x, y, 0, 0, m),
        .enter => engine.pointer(v, .enter, x, y, 0, 0, m),
        .leave => engine.pointer(v, .leave, x, y, 0, 0, m),
        .button_press => {
            if (ev.button == 4 or ev.button == 5) return engine.scroll(v, x, y, 0, @as(f32, if (ev.button == 4) -1 else 1) * @as(f32, if (data(w).kind == .chromium) 2.5 else 1), m);
            if (focus_mod.accepts(w)) focus_mod.set(w.app, w);
            engine.pointer(v, .press, x, y, ev.button, ev.count, m);
        },
        .button_release => if (ev.button < 4) engine.pointer(v, .release, x, y, ev.button, 1, m),
        // A notch of a mouse wheel: 100 pixels in Chromium, as Chrome
        // scrolls, and 40 in the engines of the system.
        .mouse_wheel => engine.scroll(v, x, y, 0, -ev.delta / 120 * @as(f32, if (data(w).kind == .chromium) 2.5 else 1), m),
        .touchpad_scroll => {
            const dx: f32 = @floatFromInt(@as(i16, @truncate(ev.touch >> 16)));
            const dy: f32 = @floatFromInt(@as(i16, @truncate(ev.touch)));
            engine.scroll(v, x, y, -dx / 40, -dy / 40, m);
        },
        .key_press, .key_release => engine.key(v, ev.type == .key_press, ev.keysym, ev.text, m),
        .focus_in => engine.focus(v, true),
        .focus_out => engine.focus(v, false),
        else => {},
    }
}

// ---- Messages of the engine ----

/// The drain hook of the app: the messages of the views of this app.
fn drain(app: *App) bool {
    var msgs: std.ArrayListUnmanaged(hub.Msg) = .empty;
    defer hub.freeList(&msgs);
    hub.take(app, &msgs);
    var ran = false;
    for (msgs.items) |m| {
        const w = for (live.items) |x| {
            if (x.app == app and x.alive() and data(x).id == m.view) break x;
        } else continue;
        app.enter();
        defer app.leave();
        handle(w, m) catch {};
        ran = true;
    }
    return ran;
}

fn handle(w: *Widget, m: hub.Msg) !void {
    const d = data(w);
    const app = w.app;
    switch (m.kind) {
        .frame => {
            const v = d.view orelse return;
            // A view with a surface of its own has no pixels to take: the
            // paint gives the surface to the backend (ztk#2402).
            if (d.surface) {
                w.invalidate(.{});
                return;
            }
            if (takeNewFrame(w, d, v)) w.invalidate(.{});
        },
        .title => {
            try setText(app, &d.title, m.text);
            app.virtualEventData(w, "WebviewTitle", m.text);
        },
        .url => {
            try setText(app, &d.url, m.text);
            app.virtualEventData(w, "WebviewNavigate", m.text);
        },
        .loaded => {
            // A new page has no field in focus yet.
            d.editing = false;
            app.virtualEventData(w, "WebviewLoaded", m.text);
        },
        .navigate => {
            const allow = navigate(w, m.text);
            if (d.view) |v| engine.decide(v, m.token, allow);
        },
        .crashed => {},
        .editing => d.editing = std.mem.eql(u8, m.text, "1"),
        .cursor => {
            d.cursor = @import("../platform/platform.zig").Cursor.fromCss(m.text);
            if (envOn("ZTK_WEBVIEW_STATS")) stats("ztk::webview: cursor {s}\n", .{m.text});
        },
        .message => try message(w, m.text),
        .request => try requestEvent(w, m.text),
        .devtools_result => try devtoolsResult(w, m),
        .devtools_event => try devtoolsEvent(w, m.text),
        .download => try fieldsEvent(w, "WebviewDownload", &download_keys, m.text),
        .resource_ask => {
            const v = d.view orelse return;
            var ans: engine.Answer = .{ .token = m.token };
            requestAnswer(w, m.text, &ans);
            engine.decideRequest(v, ans);
        },
    }
}

/// The answer of a call of the DevTools Protocol: the result as a Tcl
/// value, or the message of the error.
fn devtoolsResult(w: *Widget, m: hub.Msg) !void {
    const it = w.app.it;
    const saved = it.result;
    defer it.result = saved;
    const ok = (m.token >> 32) & 1 == 1;
    const id: u32 = @truncate(m.token);
    const owned = try it.alloc().dupe(u8, m.text);
    const parsed = ztcl.json.build.parse(it, owned, .{ .null_value = Value.empty }) catch Value{ .str = owned };
    if (ok) return finish(w, id, true, try it.str(parsed));
    const dict = it.list(parsed) catch &.{};
    const msg = if (dictGet(it, dict, "message")) |mv| try it.str(mv) else m.text;
    return finish(w, id, false, msg);
}

/// An event of the DevTools Protocol: the script of `devtools on` runs
/// with the parameters as a Tcl value.
fn devtoolsEvent(w: *Widget, line: []const u8) !void {
    const app = w.app;
    const it = app.it;
    const cut = std.mem.indexOfScalar(u8, line, 0x1f) orelse return;
    const name = line[0..cut];
    const cmd = data(w).devtools_ons.get(name) orelse return;
    const saved = it.result;
    defer it.result = saved;
    const owned = try it.alloc().dupe(u8, line[cut + 1 ..]);
    const arg = ztcl.json.build.parse(it, owned, .{ .null_value = Value.empty }) catch Value.empty;
    const words = if (heldOf(w, 'd', name)) |hv| try it.alloc().dupe(Value, &.{ hv, arg }) else try commandWords(it, cmd, &.{arg});
    _ = callGlobal(app, words) catch |e| app.backgroundError(e);
}

/// The keys of the dict of <<WebviewDownload>>, in the order of the
/// fields of the engine.
const download_keys = [_][]const u8{ "id", "url", "file", "state", "received", "total", "percent" };

/// The virtual event NAME with a dict of KEYS and the fields of the
/// engine, each after a byte 0x1f.
fn fieldsEvent(w: *Widget, name: []const u8, keys: []const []const u8, fields: []const u8) !void {
    const a = w.app.gpa;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(a);
    var parts = std.mem.splitScalar(u8, fields, 0x1f);
    for (keys, 0..) |k, i| {
        if (i > 0) try out.append(a, ' ');
        try ztcl.value.appendElement(a, &out, k, i == 0);
        try out.append(a, ' ');
        try ztcl.value.appendElement(a, &out, parts.next() orelse "", false);
    }
    w.app.virtualEventData(w, name, out.items);
}

/// The keys of the dict of `-request`, in the order of the fields of the
/// engine.
const ask_keys = [_][]const u8{ "id", "method", "url", "type" };

/// Runs `-request` with the dict of a request, and reads the dict of its
/// answer into `ans`. An error of the script lets the request go on.
fn requestAnswer(w: *Widget, fields: []const u8, ans: *engine.Answer) void {
    const app = w.app;
    const it = app.it;
    const cmd = text(w, "-request");
    if (cmd.len == 0) return;
    const a = it.alloc();
    var dict: std.ArrayList(u8) = .empty;
    var parts = std.mem.splitScalar(u8, fields, 0x1f);
    for (ask_keys, 0..) |k, i| {
        if (i > 0) dict.append(a, ' ') catch return;
        ztcl.value.appendElement(a, &dict, k, i == 0) catch return;
        dict.append(a, ' ') catch return;
        ztcl.value.appendElement(a, &dict, parts.next() orelse "", false) catch return;
    }
    const arg: Value = .{ .str = dict.items };
    const words = if (options.get(w, "-request").held) |hv| a.dupe(Value, &.{ hv, arg }) catch return else commandWords(it, cmd, &.{arg}) catch return;
    const saved = it.result;
    defer it.result = saved;
    const res = callGlobal(app, words) catch |e| return app.backgroundError(e);
    readAnswer(it, res, ans) catch |e| {
        // A bad answer lets the request go on as it is.
        ans.* = .{ .token = ans.token };
        app.backgroundError(e);
    };
}

/// The dict of an answer of `-request`: `block`, `url`, `headers`,
/// `status`, `mime`, and `body`.
fn readAnswer(it: *ztcl.Interp, res: Value, ans: *engine.Answer) ztcl.Error!void {
    const a = it.alloc();
    const items = try it.list(res);
    if (items.len % 2 != 0) return it.failCode("ZTK WEBVIEW REQUEST", "ztk::webview: the answer of -request is no dict", .{});
    var k: usize = 0;
    while (k < items.len) : (k += 2) {
        const key = try it.str(items[k]);
        const val = items[k + 1];
        const eq = std.mem.eql;
        if (eq(u8, key, "block")) {
            ans.block = options.parseBool(try it.str(val)) orelse return it.fail("expected boolean value but got \"{s}\"", .{try it.str(val)});
        } else if (eq(u8, key, "url")) {
            ans.url = try it.str(val);
        } else if (eq(u8, key, "headers")) {
            const hs = try it.list(val);
            if (hs.len % 2 != 0) return it.failCode("ZTK WEBVIEW REQUEST", "ztk::webview: the headers of -request are no dict", .{});
            var out: std.ArrayList(u8) = .empty;
            for (hs, 0..) |h, i| {
                if (i > 0) try out.append(a, 0x1f);
                try out.appendSlice(a, try it.str(h));
            }
            ans.headers = out.items;
        } else if (eq(u8, key, "status")) {
            const n = try it.int(val);
            if (n < 100 or n > 999) return it.failCode("ZTK WEBVIEW REQUEST", "ztk::webview: bad status {d} of -request", .{n});
            ans.status = @intCast(n);
            ans.serve = true;
        } else if (eq(u8, key, "mime")) {
            ans.mime = try it.str(val);
            ans.serve = true;
        } else if (eq(u8, key, "body")) {
            ans.body = try it.str(val);
            ans.serve = true;
        } else return it.failCode("ZTK WEBVIEW REQUEST", "ztk::webview: bad key \"{s}\" of -request: must be block, url, headers, status, mime, or body", .{key});
    }
}

/// The keys of the dict of <<WebviewRequest>>, in the order of the
/// fields of the engine.
const request_keys = [_][]const u8{ "id", "method", "url", "type", "status", "mime", "bytes", "start", "response", "end", "error" };

/// <<WebviewRequest>> with the dict of one request: its fields come
/// from the engine, each after a byte 0x1f.
fn requestEvent(w: *Widget, fields: []const u8) !void {
    if (!data(w).traffic) return;
    const a = w.app.gpa;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(a);
    var parts = std.mem.splitScalar(u8, fields, 0x1f);
    for (request_keys, 0..) |k, i| {
        const val = parts.next() orelse "";
        if (i > 0) try out.append(a, ' ');
        try ztcl.value.appendElement(a, &out, k, i == 0);
        try out.append(a, ' ');
        try ztcl.value.appendElement(a, &out, val, false);
    }
    w.app.virtualEventData(w, "WebviewRequest", out.items);
}

/// Runs `-navigate` with the URL. False blocks the navigation.
fn navigate(w: *Widget, target: []const u8) bool {
    const app = w.app;
    const it = app.it;
    const cmd = text(w, "-navigate");
    if (cmd.len == 0) return true;
    const a = it.alloc();
    const where: Value = .{ .str = a.dupe(u8, target) catch return false };
    // A command value of ztcl is the first word as it is (ztk#2247).
    const words = if (options.get(w, "-navigate").held) |v| a.dupe(Value, &.{ v, where }) catch return false else commandWords(it, cmd, &.{where}) catch return false;
    const res = callGlobal(app, words) catch |e| {
        app.backgroundError(e);
        return false;
    };
    const s = it.str(res) catch return false;
    return options.parseBool(s) orelse true;
}

/// The words of a command prefix with `extra` appended.
fn commandWords(it: *ztcl.Interp, prefix: []const u8, extra: []const Value) ztcl.Error![]const Value {
    const a = it.alloc();
    const head = try it.list(.{ .str = prefix });
    const out = try a.alloc(Value, head.len + extra.len);
    @memcpy(out[0..head.len], head);
    @memcpy(out[head.len..], extra);
    return out;
}

/// Calls the words at the global level, as a callback of the event loop.
fn callGlobal(app: *App, words: []const Value) ztcl.Error!Value {
    const it = app.it;
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
    }
    return it.callWords(words);
}

/// The value of the key `k` of a dict, or null.
fn dictGet(it: *ztcl.Interp, dict: []const Value, k: []const u8) ?Value {
    var i: usize = 0;
    while (i + 1 < dict.len) : (i += 2) {
        const key = it.str(dict[i]) catch return null;
        if (std.mem.eql(u8, key, k)) return dict[i + 1];
    }
    return null;
}

fn message(w: *Widget, json: []const u8) !void {
    const app = w.app;
    const it = app.it;
    const saved = it.result;
    defer it.result = saved;
    // The strings of the parsed values point into the text, and a script
    // can keep them in a variable, so the text goes into the arena of
    // the interpreter first.
    const owned = it.alloc().dupe(u8, json) catch return error.OutOfMemory;
    const parsed = ztcl.json.build.parse(it, owned, .{ .null_value = Value.empty }) catch return;
    const dict = it.list(parsed) catch return;
    const t = it.str(dictGet(it, dict, "t") orelse return) catch return;
    if (std.mem.eql(u8, t, "c")) return pageCall(w, dict);
    if (std.mem.eql(u8, t, "e")) {
        const name = it.str(dictGet(it, dict, "n") orelse return) catch return;
        const cmd = data(w).ons.get(name) orelse return;
        const arg = dictGet(it, dict, "d") orelse Value.empty;
        const words = if (heldOf(w, 'o', name)) |hv| try it.alloc().dupe(Value, &.{ hv, arg }) else try commandWords(it, cmd, &.{arg});
        _ = callGlobal(app, words) catch |e| app.backgroundError(e);
        return;
    }
    if (std.mem.eql(u8, t, "r")) return answer(w, dict);
    if (std.mem.eql(u8, t, "m")) {
        const ty = it.str(dictGet(it, dict, "m") orelse return) catch return;
        app.virtualEventData(w, "WebviewCodecs", ty);
    }
}

/// `ztk.call(NAME, ...)` of the page.
fn pageCall(w: *Widget, dict: []const Value) !void {
    const app = w.app;
    const it = app.it;
    const d = data(w);
    const id = it.int(dictGet(it, dict, "i") orelse return) catch return;
    const name = it.str(dictGet(it, dict, "n") orelse return) catch return;
    const args = it.list(dictGet(it, dict, "a") orelse Value.empty) catch return;
    var js: std.ArrayList(u8) = .empty;
    const a = it.alloc();
    const b = d.binds.get(name) orelse {
        try js.print(a, "ztk._r({d},false,", .{id});
        try jsonString(a, &js, "ztk.call: no command for the name \"");
        js.items.len -= 1;
        try jsonEscape(a, &js, name);
        try js.appendSlice(a, "\\\"\",\"ZTK WEBVIEW NONAME\")");
        return run(w, js.items);
    };
    const words = if (heldOf(w, 'b', name)) |hv| blk: {
        const all = try a.alloc(Value, args.len + 1);
        all[0] = hv;
        @memcpy(all[1..], args);
        break :blk all;
    } else try commandWords(it, b[1..], args);
    if (callGlobal(app, words)) |res| {
        const s = try it.str(res);
        try js.print(a, "ztk._r({d},true,", .{id});
        if (b[0] == 'j') {
            if (!validJson(it, s)) {
                js.clearRetainingCapacity();
                try js.print(a, "ztk._r({d},false,", .{id});
                try jsonString(a, &js, "ztk::webview: the result of the command is not JSON text");
                try js.appendSlice(a, ",\"ZTK WEBVIEW JSON\")");
                return run(w, js.items);
            }
            try js.appendSlice(a, s);
        } else try jsonString(a, &js, s);
        try js.appendSlice(a, ")");
    } else |e| {
        if (e != error.TclError) return e;
        it.finishError() catch {};
        const msg = it.str(it.result) catch "";
        const code = it.str(it.error_code) catch "";
        try js.print(a, "ztk._r({d},false,", .{id});
        try jsonString(a, &js, msg);
        try js.append(a, ',');
        try jsonString(a, &js, code);
        try js.append(a, ')');
    }
    return run(w, js.items);
}

fn run(w: *Widget, js: []const u8) void {
    if (data(w).view) |v| engine.run(v, js);
}

fn validJson(it: *ztcl.Interp, s: []const u8) bool {
    const saved = it.result;
    defer it.result = saved;
    ztcl.json.build.validate(it, s, .{}) catch return false;
    return true;
}

/// The answer of `eval` or `call`.
fn answer(w: *Widget, dict: []const Value) !void {
    const it = w.app.it;
    const id = it.int(dictGet(it, dict, "i") orelse return) catch return;
    const ok_word = it.str(dictGet(it, dict, "ok") orelse return) catch return;
    const ok = std.mem.eql(u8, ok_word, "true");
    const value = try it.str(dictGet(it, dict, "v") orelse Value.empty);
    return finish(w, @intCast(id), ok, value);
}

/// The answer of the request `id`: a waiting call gets it, or its
/// `-command` or `-errorcommand` runs.
fn finish(w: *Widget, id: u32, ok: bool, value: []const u8) !void {
    const app = w.app;
    const it = app.it;
    const d = data(w);
    const idx = for (d.requests.items, 0..) |r, i| {
        if (r.id == id) break i;
    } else return;
    const r = d.requests.items[idx];
    if (r.owed) app.inbox_owed -|= 1;
    r.owed = false;
    if (r.sync) {
        r.done = true;
        r.ok = ok;
        r.value = app.gpa.dupe(u8, value) catch return error.OutOfMemory;
        return;
    }
    _ = d.requests.orderedRemove(idx);
    defer freeRequest(app, r);
    const cmd = if (ok) r.command else r.errcommand;
    if (cmd.len == 0) {
        if (ok) return;
        app.backgroundError(it.failCode(if (r.devtools) "ZTK WEBVIEW DEVTOOLS" else "ZTK WEBVIEW JS", "{s}", .{value}));
        return;
    }
    const a = it.alloc();
    const arg: Value = .{ .str = try a.dupe(u8, value) };
    const words = if (r.held[if (ok) 0 else 1]) |hv| try a.dupe(Value, &.{ hv, arg }) else try commandWords(it, cmd, &.{arg});
    _ = callGlobal(app, words) catch |e| app.backgroundError(e);
}

// ---- JSON text ----

fn jsonEscape(a: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8) !void {
    for (s) |c| switch (c) {
        '"' => try out.appendSlice(a, "\\\""),
        '\\' => try out.appendSlice(a, "\\\\"),
        '\n' => try out.appendSlice(a, "\\n"),
        '\r' => try out.appendSlice(a, "\\r"),
        '\t' => try out.appendSlice(a, "\\t"),
        0...8, 11, 12, 14...0x1f, 0x7f => try out.print(a, "\\u{x:0>4}", .{c}),
        else => try out.append(a, c),
    };
}

/// Appends `s` as a JSON string. U+2028 and U+2029 are escaped too, so
/// the text is also a JavaScript string in each engine.
fn jsonString(a: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8) !void {
    try out.append(a, '"');
    var i: usize = 0;
    while (i < s.len) {
        if (i + 2 < s.len and s[i] == 0xe2 and s[i + 1] == 0x80 and (s[i + 2] == 0xa8 or s[i + 2] == 0xa9)) {
            try out.appendSlice(a, if (s[i + 2] == 0xa8) "\\u2028" else "\\u2029");
            i += 3;
            continue;
        }
        try jsonEscape(a, out, s[i .. i + 1]);
        i += 1;
    }
    try out.append(a, '"');
}

// ---- Subcommands ----

fn wrong(it: *ztcl.Interp, w: *Widget, comptime usage: []const u8) ztcl.Error {
    return it.fail("wrong # args: should be \"{s} " ++ usage ++ "\"", .{w.path});
}

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const d = data(w);
    const app = w.app;
    const sub = try it.str(argv[1]);
    const a = it.alloc();
    const eq = std.mem.eql;
    if (eq(u8, sub, "load")) {
        if (argv.len != 3) return wrong(it, w, "load url");
        load(w, .{ .url = try it.str(argv[2]) }) catch return error.OutOfMemory;
        return Value.empty;
    }
    if (eq(u8, sub, "html")) {
        if (argv.len != 3 and argv.len != 4) return wrong(it, w, "html text ?baseurl?");
        loadHtml(w, .{ .html = try it.str(argv[2]), .base = if (argv.len == 4) try it.str(argv[3]) else "" }) catch return error.OutOfMemory;
        return Value.empty;
    }
    if (eq(u8, sub, "url")) {
        if (argv.len != 2) return wrong(it, w, "url");
        return .{ .str = try a.dupe(u8, d.url.items) };
    }
    if (eq(u8, sub, "title")) {
        if (argv.len != 2) return wrong(it, w, "title");
        return .{ .str = try a.dupe(u8, d.title.items) };
    }
    if (eq(u8, sub, "engine")) {
        // `.w engine -reason`: why the engine of `-engine` does not run,
        // or "".
        if (argv.len == 3 and eq(u8, try it.str(argv[2]), "-reason")) return .{ .str = try a.dupe(u8, d.fallback) };
        if (argv.len != 2) return it.fail("wrong # args: should be \"{s} engine ?-reason?\"", .{w.path});
        return .{ .str = if (d.placeholder) "none" else engine.name(d.kind) };
    }
    if (eq(u8, sub, "back") or eq(u8, sub, "forward") or eq(u8, sub, "reload") or eq(u8, sub, "stop")) {
        if (argv.len != 2) return it.fail("wrong # args: should be \"{s} {s}\"", .{ w.path, sub });
        if (ensureView(w)) |v| {
            if (eq(u8, sub, "back")) engine.back(v) else if (eq(u8, sub, "forward")) engine.forward(v) else if (eq(u8, sub, "reload")) engine.reload(v) else engine.stop(v);
        }
        return Value.empty;
    }
    if (eq(u8, sub, "bind")) return bindSub(w, it, argv);
    if (eq(u8, sub, "on")) {
        if (argv.len != 3 and argv.len != 4) return wrong(it, w, "on event ?cmd?");
        const name = try it.str(argv[2]);
        if (argv.len == 3) {
            if (heldOf(w, 'o', name)) |hv| return hv;
            return .{ .str = if (d.ons.get(name)) |c| try a.dupe(u8, c) else "" };
        }
        const cmd = try it.str(argv[3]);
        try putOwned(app, &d.ons, name, cmd);
        try setHeld(w, 'o', name, argv[3]);
        return Value.empty;
    }
    if (eq(u8, sub, "emit")) {
        var i: usize = 2;
        var json = false;
        if (i < argv.len and eq(u8, try it.str(argv[i]), "-json")) {
            json = true;
            i += 1;
        }
        if (argv.len - i != 1 and argv.len - i != 2) return wrong(it, w, "emit ?-json? event ?data?");
        var js: std.ArrayList(u8) = .empty;
        try js.appendSlice(a, "ztk._e(");
        try jsonString(a, &js, try it.str(argv[i]));
        try js.append(a, ',');
        const dv = if (argv.len - i == 2) try it.str(argv[i + 1]) else "";
        if (json) {
            if (!validJson(it, dv)) return badJson(it, dv);
            try js.appendSlice(a, dv);
        } else try jsonString(a, &js, dv);
        try js.append(a, ')');
        if (ensureView(w)) |v| engine.run(v, js.items);
        return Value.empty;
    }
    if (eq(u8, sub, "devtools")) return devtoolsSub(w, it, argv);
    if (eq(u8, sub, "cookies")) return cookiesSub(w, it, argv);
    if (eq(u8, sub, "traffic")) {
        if (argv.len == 2) return .{ .str = if (d.traffic) "1" else "0" };
        if (argv.len != 3) return wrong(it, w, "traffic ?on|off?");
        const on = options.parseBool(try it.str(argv[2])) orelse return it.fail("expected boolean value but got \"{s}\"", .{try it.str(argv[2])});
        const v = ensureView(w) orelse return unsupported(it, w, "traffic");
        if (!engine.setTraffic(v, on)) return unsupported(it, w, "traffic");
        d.traffic = on;
        return Value.empty;
    }
    if (eq(u8, sub, "eval") or eq(u8, sub, "call")) return request(w, it, argv, eq(u8, sub, "call"));
    return null;
}

/// `.w devtools call ?-command cmd? ?-errorcommand cmd? ?-timeout ms?
/// method ?params?` and `.w devtools on event ?script?`.
fn devtoolsSub(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const d = data(w);
    const app = w.app;
    const a = it.alloc();
    const usage = "devtools call ?-command cmd? ?-errorcommand cmd? ?-timeout ms? method ?params?\" or \"{s} devtools on event ?script?";
    if (argv.len < 3) return it.fail("wrong # args: should be \"{s} " ++ usage ++ "\"", .{ w.path, w.path });
    const what = try it.str(argv[2]);
    if (std.mem.eql(u8, what, "on")) {
        if (argv.len != 4 and argv.len != 5) return it.fail("wrong # args: should be \"{s} devtools on event ?script?\"", .{w.path});
        const name = try it.str(argv[3]);
        if (argv.len == 4) {
            if (heldOf(w, 'd', name)) |hv| return hv;
            return .{ .str = if (d.devtools_ons.get(name)) |c| try a.dupe(u8, c) else "" };
        }
        const cmd = try it.str(argv[4]);
        if (cmd.len > 0) {
            const v = ensureView(w) orelse return unsupported(it, w, "DevTools Protocol");
            if (!engine.devtoolsCall(v, 0, "")) return unsupported(it, w, "DevTools Protocol");
        }
        try putOwned(app, &d.devtools_ons, name, cmd);
        try setHeld(w, 'd', name, argv[4]);
        return Value.empty;
    }
    if (!std.mem.eql(u8, what, "call")) return it.fail("bad option \"{s}\": must be call or on", .{what});
    var command: []const u8 = "";
    var errcommand: []const u8 = "";
    var held: [2]?Value = .{ null, null };
    var timeout_ms: i64 = 10_000;
    var i: usize = 3;
    while (i < argv.len) {
        const o = try it.str(argv[i]);
        if (o.len == 0 or o[0] != '-') break;
        if (std.mem.eql(u8, o, "--")) {
            i += 1;
            break;
        }
        const known = std.mem.eql(u8, o, "-command") or std.mem.eql(u8, o, "-errorcommand") or std.mem.eql(u8, o, "-timeout");
        if (!known) return it.fail("bad option \"{s}\": must be -command, -errorcommand, or -timeout", .{o});
        if (i + 1 >= argv.len) return it.fail("value for \"{s}\" missing", .{o});
        if (std.mem.eql(u8, o, "-command")) {
            command = try it.str(argv[i + 1]);
            held[0] = if (it.holdsCommandValue(argv[i + 1])) argv[i + 1] else null;
        }
        if (std.mem.eql(u8, o, "-errorcommand")) {
            errcommand = try it.str(argv[i + 1]);
            held[1] = if (it.holdsCommandValue(argv[i + 1])) argv[i + 1] else null;
        }
        if (std.mem.eql(u8, o, "-timeout")) timeout_ms = try it.int(argv[i + 1]);
        i += 2;
    }
    if (argv.len - i != 1 and argv.len - i != 2) return it.fail("wrong # args: should be \"{s} devtools call ?-command cmd? ?-errorcommand cmd? ?-timeout ms? method ?params?\"", .{w.path});
    const params = if (argv.len - i == 2) try it.str(argv[i + 1]) else "{}";
    if (!validJson(it, params) or std.mem.trimStart(u8, params, " \t\r\n")[0] != '{') return badJson(it, params);
    return devtoolsRequest(w, it, try it.str(argv[i]), params, .{ .command = command, .errcommand = errcommand, .held = held, .timeout_ms = timeout_ms });
}

const CallOpts = struct {
    command: []const u8 = "",
    errcommand: []const u8 = "",
    held: [2]?Value = .{ null, null },
    timeout_ms: i64 = 10_000,
};

/// Calls METHOD of the DevTools Protocol with the JSON object PARAMS:
/// waits for the result, or gives it to `-command` later.
fn devtoolsRequest(w: *Widget, it: *ztcl.Interp, method: []const u8, params: []const u8, o: CallOpts) ztcl.Error!?Value {
    const d = data(w);
    const app = w.app;
    const a = it.alloc();
    const command = o.command;
    const errcommand = o.errcommand;
    const held = o.held;
    const v = ensureView(w) orelse return unsupported(it, w, "DevTools Protocol");
    const r = app.gpa.create(Request) catch return error.OutOfMemory;
    r.* = .{ .id = d.next_request, .sync = command.len == 0 and errcommand.len == 0, .devtools = true };
    d.next_request +%= 1;
    if (d.next_request == 0) d.next_request = 1;
    r.command = app.gpa.dupe(u8, command) catch {
        app.gpa.destroy(r);
        return error.OutOfMemory;
    };
    r.errcommand = app.gpa.dupe(u8, errcommand) catch {
        freeRequest(app, r);
        return error.OutOfMemory;
    };
    var msg: std.ArrayList(u8) = .empty;
    try msg.print(a, "{{\"id\":{d},\"method\":", .{r.id});
    try jsonString(a, &msg, method);
    try msg.print(a, ",\"params\":{s}}}", .{params});
    if (!engine.devtoolsCall(v, r.id, msg.items)) {
        freeRequest(app, r);
        return unsupported(it, w, "DevTools Protocol");
    }
    for (held) |h| if (h) |hv| try it.hold(hv);
    r.held = held;
    d.requests.append(app.gpa, r) catch {
        freeRequest(app, r);
        return error.OutOfMemory;
    };
    app.inbox_owed += 1;
    if (!r.sync) return Value.empty;
    return try wait(w, r, o.timeout_ms);
}

/// `.w cookies get ?url?`, `.w cookies set name value ?-option value
/// ...?`, and `.w cookies delete name ?-option value ...?`, through the
/// methods of the domain Network of the DevTools Protocol.
fn cookiesSub(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const a = it.alloc();
    const usage = "wrong # args: should be \"{s} cookies get ?url?\" or \"{s} cookies set name value ?-option value ...?\" or \"{s} cookies delete name ?-option value ...?\"";
    if (argv.len < 3) return it.fail(usage, .{ w.path, w.path, w.path });
    const what = try it.str(argv[2]);
    const eq = std.mem.eql;
    if (eq(u8, what, "get")) {
        if (argv.len > 4) return it.fail("wrong # args: should be \"{s} cookies get ?url?\"", .{w.path});
        var params: std.ArrayList(u8) = .empty;
        try params.append(a, '{');
        if (argv.len == 4) {
            try params.appendSlice(a, "\"urls\":[");
            try jsonString(a, &params, try it.str(argv[3]));
            try params.append(a, ']');
        }
        try params.append(a, '}');
        const res = (try devtoolsRequest(w, it, "Network.getCookies", params.items, .{})).?;
        const dict = try it.list(res);
        return dictGet(it, dict, "cookies") orelse Value.empty;
    }
    const set = eq(u8, what, "set");
    if (!set and !eq(u8, what, "delete")) return it.fail("bad option \"{s}\": must be delete, get, or set", .{what});
    const first: usize = if (set) 5 else 4;
    if (argv.len < first or (argv.len - first) % 2 != 0) {
        return if (set) it.fail("wrong # args: should be \"{s} cookies set name value ?-option value ...?\"", .{w.path}) else it.fail("wrong # args: should be \"{s} cookies delete name ?-option value ...?\"", .{w.path});
    }
    var params: std.ArrayList(u8) = .empty;
    try params.appendSlice(a, "{\"name\":");
    try jsonString(a, &params, try it.str(argv[3]));
    if (set) {
        try params.appendSlice(a, ",\"value\":");
        try jsonString(a, &params, try it.str(argv[4]));
    }
    var k = first;
    while (k < argv.len) : (k += 2) {
        const o = try it.str(argv[k]);
        const val = argv[k + 1];
        const strings = [_][2][]const u8{ .{ "-url", "url" }, .{ "-domain", "domain" }, .{ "-path", "path" } };
        const key = for (strings) |s| {
            if (eq(u8, o, s[0])) break s[1];
        } else "";
        if (key.len > 0) {
            try params.print(a, ",\"{s}\":", .{key});
            try jsonString(a, &params, try it.str(val));
        } else if (set and (eq(u8, o, "-secure") or eq(u8, o, "-httponly"))) {
            const b = options.parseBool(try it.str(val)) orelse return it.fail("expected boolean value but got \"{s}\"", .{try it.str(val)});
            try params.print(a, ",\"{s}\":{s}", .{ if (eq(u8, o, "-secure")) "secure" else "httpOnly", if (b) "true" else "false" });
        } else if (set and eq(u8, o, "-expires")) {
            try params.print(a, ",\"expires\":{d}", .{try it.int(val)});
        } else {
            return if (set) it.fail("bad option \"{s}\": must be -domain, -expires, -httponly, -path, -secure, or -url", .{o}) else it.fail("bad option \"{s}\": must be -domain, -path, or -url", .{o});
        }
    }
    try params.append(a, '}');
    const res = (try devtoolsRequest(w, it, if (set) "Network.setCookie" else "Network.deleteCookies", params.items, .{})).?;
    if (set) {
        const dict = try it.list(res);
        const ok = if (dictGet(it, dict, "success")) |s| options.parseBool(try it.str(s)) orelse false else true;
        if (!ok) return it.failCode("ZTK WEBVIEW COOKIE", "ztk::webview: the engine did not set the cookie \"{s}\"", .{try it.str(argv[3])});
    }
    return Value.empty;
}

/// The error of a subcommand that the engine of the view does not have.
fn unsupported(it: *ztcl.Interp, w: *Widget, comptime sub: []const u8) ztcl.Error {
    const d = data(w);
    const n = if (d.placeholder) "none" else engine.name(d.kind);
    return it.failCode("ZTK WEBVIEW UNSUPPORTED", "ztk::webview: the engine {s} has no " ++ sub, .{n});
}

fn badJson(it: *ztcl.Interp, s: []const u8) ztcl.Error {
    return it.failCode("ZTK WEBVIEW JSON", "ztk::webview: bad JSON text \"{s}\"", .{s[0..@min(s.len, 60)]});
}

fn putOwned(app: *App, map: *std.StringArrayHashMapUnmanaged([]u8), name: []const u8, cmd: []const u8) ztcl.Error!void {
    const gpa = app.gpa;
    if (map.fetchSwapRemove(name)) |old| {
        gpa.free(old.key);
        gpa.free(old.value);
    }
    if (cmd.len == 0) return;
    const k = gpa.dupe(u8, name) catch return error.OutOfMemory;
    errdefer gpa.free(k);
    const c = gpa.dupe(u8, cmd) catch return error.OutOfMemory;
    map.put(gpa, k, c) catch {
        gpa.free(c);
        return error.OutOfMemory;
    };
}

/// The held command value of `bind` (`kind` 'b') or `on` ('o') of `name`.
fn heldOf(w: *Widget, kind: u8, name: []const u8) ?Value {
    var buf: [256]u8 = undefined;
    if (name.len + 1 > buf.len) return null;
    buf[0] = kind;
    @memcpy(buf[1..][0..name.len], name);
    return data(w).held.get(buf[0 .. name.len + 1]);
}

/// Holds `v` for `bind` or `on` of `name` when it is a command value,
/// and releases the value before it.
fn setHeld(w: *Widget, kind: u8, name: []const u8, v: Value) ztcl.Error!void {
    const d = data(w);
    const app = w.app;
    const key = try std.mem.concat(app.gpa, u8, &.{ &.{kind}, name });
    if (d.held.fetchSwapRemove(key)) |old| {
        app.gpa.free(old.key);
        app.it.release(old.value);
    }
    if (!app.it.holdsCommandValue(v)) {
        app.gpa.free(key);
        return;
    }
    try app.it.hold(v);
    d.held.put(app.gpa, key, v) catch {
        app.it.release(v);
        app.gpa.free(key);
        return error.OutOfMemory;
    };
}

fn bindSub(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const d = data(w);
    var i: usize = 2;
    var json = false;
    if (i < argv.len and std.mem.eql(u8, try it.str(argv[i]), "-json")) {
        json = true;
        i += 1;
    }
    if (argv.len - i != 1 and argv.len - i != 2) return wrong(it, w, "bind ?-json? name ?cmd?");
    const name = try it.str(argv[i]);
    if (argv.len - i == 1) {
        if (heldOf(w, 'b', name)) |hv| return hv;
        return .{ .str = if (d.binds.get(name)) |b| try it.alloc().dupe(u8, b[1..]) else "" };
    }
    const cmd = try it.str(argv[i + 1]);
    const tagged = if (cmd.len == 0) "" else try std.mem.concat(it.alloc(), u8, &.{ if (json) "j" else "s", cmd });
    try putOwned(w.app, &d.binds, name, tagged);
    try setHeld(w, 'b', name, argv[i + 1]);
    return Value.empty;
}

/// `eval` and `call`.
fn request(w: *Widget, it: *ztcl.Interp, argv: []const Value, is_call: bool) ztcl.Error!?Value {
    const d = data(w);
    const app = w.app;
    const a = it.alloc();
    const usage = if (is_call) "call ?-json? ?-command cmd? ?-errorcommand cmd? ?-timeout ms? function ?arg ...?" else "eval ?-command cmd? ?-errorcommand cmd? ?-timeout ms? script";
    var command: []const u8 = "";
    var errcommand: []const u8 = "";
    var held: [2]?Value = .{ null, null };
    var timeout_ms: i64 = 10_000;
    var json = false;
    var i: usize = 2;
    while (i < argv.len) {
        const o = try it.str(argv[i]);
        if (o.len == 0 or o[0] != '-') break;
        if (std.mem.eql(u8, o, "--")) {
            i += 1;
            break;
        }
        if (is_call and std.mem.eql(u8, o, "-json")) {
            json = true;
            i += 1;
            continue;
        }
        // A script of `eval` can start with "-": a word that is no option
        // is the script.
        const known = std.mem.eql(u8, o, "-command") or std.mem.eql(u8, o, "-errorcommand") or std.mem.eql(u8, o, "-timeout");
        if (!known) {
            if (!is_call and i + 1 == argv.len) break;
            return it.fail("bad option \"{s}\": must be {s}-command, -errorcommand, or -timeout", .{ o, if (is_call) "-json, " else "" });
        }
        if (i + 1 >= argv.len) return it.fail("value for \"{s}\" missing", .{o});
        if (std.mem.eql(u8, o, "-command")) {
            command = try it.str(argv[i + 1]);
            held[0] = if (it.holdsCommandValue(argv[i + 1])) argv[i + 1] else null;
        }
        if (std.mem.eql(u8, o, "-errorcommand")) {
            errcommand = try it.str(argv[i + 1]);
            held[1] = if (it.holdsCommandValue(argv[i + 1])) argv[i + 1] else null;
        }
        if (std.mem.eql(u8, o, "-timeout")) timeout_ms = try it.int(argv[i + 1]);
        i += 2;
    }
    if (is_call and i >= argv.len) return it.fail("wrong # args: should be \"{s} {s}\"", .{ w.path, usage });
    if (!is_call and i + 1 != argv.len) return it.fail("wrong # args: should be \"{s} {s}\"", .{ w.path, usage });
    const v = ensureView(w) orelse return it.failCode("ZTK WEBVIEW NOENGINE", "ztk::webview: the placeholder runs no JavaScript", .{});
    const r = app.gpa.create(Request) catch return error.OutOfMemory;
    r.* = .{ .id = d.next_request, .sync = command.len == 0 and errcommand.len == 0 };
    d.next_request +%= 1;
    r.command = app.gpa.dupe(u8, command) catch {
        app.gpa.destroy(r);
        return error.OutOfMemory;
    };
    r.errcommand = app.gpa.dupe(u8, errcommand) catch {
        freeRequest(app, r);
        return error.OutOfMemory;
    };
    for (held) |h| if (h) |hv| try it.hold(hv);
    r.held = held;
    d.requests.append(app.gpa, r) catch {
        freeRequest(app, r);
        return error.OutOfMemory;
    };
    var js: std.ArrayList(u8) = .empty;
    if (is_call) {
        try js.print(a, "ztk._f({d},", .{r.id});
        try jsonString(a, &js, try it.str(argv[i]));
        try js.appendSlice(a, ",[");
        for (argv[i + 1 ..], 0..) |arg, k| {
            if (k > 0) try js.append(a, ',');
            const s = try it.str(arg);
            if (json) {
                if (!validJson(it, s)) {
                    dropRequest(w, r);
                    return badJson(it, s);
                }
                try js.appendSlice(a, s);
            } else try jsonString(a, &js, s);
        }
        try js.appendSlice(a, "])");
    } else {
        try js.print(a, "ztk._x({d},", .{r.id});
        try jsonString(a, &js, try it.str(argv[i]));
        try js.append(a, ')');
    }
    app.inbox_owed += 1;
    engine.run(v, js.items);
    if (!r.sync) return Value.empty;
    return try wait(w, r, timeout_ms);
}

fn dropRequest(w: *Widget, r: *Request) void {
    const d = data(w);
    for (d.requests.items, 0..) |x, k| if (x == r) {
        _ = d.requests.orderedRemove(k);
        break;
    };
    freeRequest(w.app, r);
}

fn wakeUp(_: ?*anyopaque) void {}

/// Runs the events of the app until the answer of `r` comes.
fn wait(w: *Widget, r: *Request, timeout_ms: i64) ztcl.Error!Value {
    const app = w.app;
    const it = app.it;
    const d = data(w);
    const deadline = app.loop.clock.now(app.loop.clock.ctx) +| @max(timeout_ms, 0) *| 1000;
    const timer = app.loop.addNative(@max(timeout_ms, 0) *| 1000, wakeUp, null) catch null;
    defer if (timer) |t| {
        _ = app.loop.cancel(t);
    };
    app.enter();
    defer app.leave();
    while (!r.done) {
        if (app.loop.clock.now(app.loop.clock.ctx) >= deadline) {
            // A late answer of the page has no command and goes nowhere.
            r.sync = false;
            r.owed = false;
            app.inbox_owed -|= 1;
            return it.failCode("ZTK WEBVIEW TIMEOUT", "ztk::webview: no answer from the page in {d} ms", .{timeout_ms});
        }
        _ = try app.doOneEvent(true);
    }
    defer dropRequest(w, r);
    if (d.gone) return it.failCode("ZTK WEBVIEW DESTROYED", "ztk::webview: the widget was destroyed", .{});
    if (!r.ok) return it.failCode(if (r.devtools) "ZTK WEBVIEW DEVTOOLS" else "ZTK WEBVIEW JS", "{s}", .{r.value});
    return .{ .str = try it.alloc().dupe(u8, r.value) };
}

pub fn register(app: *App) !void {
    try app.it.register("ztk::webview", widget.classCommand(&class));
    try app.classes.put(app.gpa, "ztk::webview", &class);
}

test "webview: JSON strings escape quotes, controls, and U+2028" {
    const a = std.testing.allocator;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(a);
    try jsonString(a, &out, "a\"b\\c\n\x01\u{2028}é");
    try std.testing.expectEqualStrings("\"a\\\"b\\\\c\\n\\u0001\\u2028é\"", out.items);
}

// ---- Native calls (src/api/widgets/webview.zig) ----

pub const Error = error{
    /// The widget is not a web view.
    NotAWebview,
};

/// A page: a URL for `load`, or the text of a page and its base URL for
/// `loadHtml`.
pub const Page = struct {
    url: []const u8 = "",
    html: []const u8 = "",
    /// The URL that relative links of `html` resolve against. Empty is `about:blank`.
    base: []const u8 = "",
};

/// An event for the listeners of `ztk.on(name, fn)` of the page.
pub const Event = struct {
    name: []const u8 = "",
    /// The data, a string in the page.
    value: []const u8 = "",
};

/// A script of the page.
pub const Script = struct {
    text: []const u8 = "",
};

fn check(w: *Widget) Error!*Data {
    if (w.class != &class or w.data == null) return error.NotAWebview;
    return data(w);
}

/// Loads the page of `page.url`, as `load URL`.
pub fn load(w: *Widget, page: Page) (Error || error{OutOfMemory})!void {
    const d = try check(w);
    if (ensureView(w)) |v| engine.load(v, page.url) else setText(w.app, &d.url, page.url) catch return error.OutOfMemory;
    w.invalidate(.{});
}

/// Shows `page.html` as a page with the base URL `page.base`, as `html TEXT ?BASEURL?`.
pub fn loadHtml(w: *Widget, page: Page) (Error || error{OutOfMemory})!void {
    const d = try check(w);
    if (ensureView(w)) |v| engine.html(v, page.html, page.base) else setText(w.app, &d.url, if (page.base.len > 0) page.base else "about:blank") catch return error.OutOfMemory;
    w.invalidate(.{});
}

/// Moves back in the history.
pub fn back(w: *Widget) Error!void {
    _ = try check(w);
    if (ensureView(w)) |v| engine.back(v);
}

/// Moves forward in the history.
pub fn forward(w: *Widget) Error!void {
    _ = try check(w);
    if (ensureView(w)) |v| engine.forward(v);
}

/// Loads the page again.
pub fn reload(w: *Widget) Error!void {
    _ = try check(w);
    if (ensureView(w)) |v| engine.reload(v);
}

/// Stops the load of the page.
pub fn stop(w: *Widget) Error!void {
    _ = try check(w);
    if (ensureView(w)) |v| engine.stop(v);
}

/// The URL of the page. Valid until the next event of the app.
pub fn url(w: *Widget) Error![]const u8 {
    return (try check(w)).url.items;
}

/// The title of the page. Valid until the next event of the app.
pub fn title(w: *Widget) Error![]const u8 {
    return (try check(w)).title.items;
}

/// Calls each listener of `ztk.on(ev.name, fn)` of the page with the string `ev.value`.
pub fn emit(w: *Widget, ev: Event) (Error || error{OutOfMemory})!void {
    _ = try check(w);
    const v = ensureView(w) orelse return;
    const gpa = w.app.gpa;
    var js: std.ArrayList(u8) = .empty;
    defer js.deinit(gpa);
    try js.appendSlice(gpa, "ztk._e(");
    try jsonString(gpa, &js, ev.name);
    try js.append(gpa, ',');
    try jsonString(gpa, &js, ev.value);
    try js.append(gpa, ')');
    engine.run(v, js.items);
}

/// Runs a script in the page and drops its value: `eval` with no answer.
pub fn eval(w: *Widget, script: Script) Error!void {
    _ = try check(w);
    if (ensureView(w)) |v| engine.run(v, script.text);
}
