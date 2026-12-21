//! `toplevel -use ID` with a container of another process on the shared
//! headless display (platform/hdisplay.zig), from the "-use" option of
//! toplevel.n and the tests of unixEmbed.test that run a second wish
//! (`dobg`). embed.zig embeds a toplevel in a container of the same
//! process; this file does it across processes with messages, as the
//! events of X go between the two clients of one window tree.
//!
//! Each side names its window on the display: the container when it is
//! made with `-container 1`, and the toplevel when it is embedded. A
//! message goes to the app of a window by the id that `winfo id` gives,
//! with no wait, so neither app blocks on the other:
//!
//! - toplevel → container: `attach CID TID`, `req CID W H` (the size
//!   that the toplevel asks: the one message that waits, for the answer
//!   `W H`, the size that the container gets), `gone CID` (the toplevel is deleted, so the
//!   container goes too), `key CID press|release KEYSYM` (a key while
//!   the app of the toplevel has no keyboard), `claim CID` (a focus in
//!   the toplevel moves the focus of the container app to the container).
//! - container → toplevel: `size TID W H` (a new size of the container
//!   that no `req` asked, with a Configure event), `focus TID 1|0`, `lost TID` (the container
//!   is deleted, so the toplevel goes too).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("base/geom.zig");
const layout = @import("layout.zig");
const widget = @import("widget.zig");
const bind = @import("bind.zig");
const App = @import("app.zig").App;
const Widget = widget.Widget;

/// The data of a container whose toplevel is in another process.
const Remote = struct {
    tid: i64,
    /// The size that the toplevel asks, or null before its first `req`.
    req: ?geom.Size = null,
    /// The size of the last `size` message.
    sent: geom.Size = .{},
    /// A `req` is in its answer: the layout sends no `size`.
    answering: bool = false,
    /// The toplevel is gone: no `lost` goes back.
    gone: bool = false,
};

pub const manager: layout.Manager = .{
    .name = "embed",
    .measure = measure,
    .arrange = arrange,
    .forget = noop,
    .release = release,
    .has_content = hasContent,
};

fn noop(_: *Widget) void {}

fn remoteOf(c: *const Widget) ?*Remote {
    return @ptrCast(@alignCast(layout.dataOf(c, &manager) orelse return null));
}

fn hasContent(c: *const Widget) bool {
    return remoteOf(c) != null;
}

fn idOf(w: *const Widget) i64 {
    return widget.windowId(w);
}

fn idText(buf: []u8, id: i64) []const u8 {
    return std.fmt.bufPrint(buf, "0x{x}", .{id}) catch unreachable;
}

fn parseId(s: []const u8) ?i64 {
    return std.fmt.parseInt(i64, s, 0) catch null;
}

fn sizeText(buf: []u8, v: i32) []const u8 {
    return std.fmt.bufPrint(buf, "{d}", .{v}) catch unreachable;
}

/// Sends a message to the app of window `to`. False when no app of the
/// display has the window, or the app has no shared display.
fn post(app: *App, to: i64, fields: []const []const u8) bool {
    return (call(app, app.gpa, to, fields, false) catch return false) != null;
}

/// Sends a message and, with `wait`, gives the answer in memory of `a`.
/// Null when no app of the display has the window.
fn call(app: *App, a: std.mem.Allocator, to: i64, fields: []const []const u8, wait: bool) !?[]const u8 {
    const sh = app.shared_display orelse return null;
    const f = sh.vt.embed orelse return null;
    var buf: [24]u8 = undefined;
    return f(sh.ctx, a, idText(&buf, to), fields, wait);
}

fn name(app: *App, w: *const Widget, on: bool) void {
    const sh = app.shared_display orelse return;
    const f = sh.vt.window orelse return;
    var buf: [24]u8 = undefined;
    f(sh.ctx, idText(&buf, idOf(w)), on) catch {};
}

/// A frame or a toplevel made with `-container 1`: other processes can
/// embed in it.
pub fn container(c: *Widget) void {
    name(c.app, c, true);
}

/// `toplevel -use CID` for a container of another process. False when no
/// app of the display has the window CID.
pub fn attach(top: *Widget, cid: i64) error{OutOfMemory}!bool {
    const app = top.app;
    var b1: [24]u8 = undefined;
    var b2: [24]u8 = undefined;
    name(app, top, true);
    if (!post(app, cid, &.{ "attach", idText(&b1, cid), idText(&b2, idOf(top)) })) {
        name(app, top, false);
        return false;
    }
    const st = app.wmOf(top);
    st.embed_remote = cid;
    @import("testcmds.zig").attach(top, cid);
    st.last_req = .{};
    // The app gets the keyboard from the container, through `focus`.
    app.focus.window_focused = false;
    return true;
}

/// For `embed.fit`: a new request of the toplevel goes to the container,
/// and the toplevel takes the size of the last `size` message.
pub fn fit(app: *App, top: *Widget) bool {
    const st = app.wmOf(top);
    const cid = st.embed_remote orelse return false;
    const w = @import("embed.zig").want(top);
    if (w.w != st.last_req.w or w.h != st.last_req.h) {
        st.last_req = w;
        var b1: [24]u8 = undefined;
        var b2: [16]u8 = undefined;
        var b3: [16]u8 = undefined;
        // The container answers with the size that it gets, as the
        // window system resizes the window of the toplevel: one Configure
        // event, with that size.
        var arena = std.heap.ArenaAllocator.init(app.gpa);
        defer arena.deinit();
        const ans = call(app, arena.allocator(), cid, &.{ "req", idText(&b1, cid), sizeText(&b2, w.w), sizeText(&b3, w.h) }, true) catch null;
        if (ans) |text| if (parseSize(text)) |sz| {
            st.remote_size = sz;
            top.cfg_geom.w = -1;
        };
    }
    const s = st.remote_size;
    if (s.w > 0 and s.h > 0 and (s.w != top.geom.w or s.h != top.geom.h)) {
        app.setTopSize(top, s);
        _ = layout.run(top);
    }
    return true;
}

/// The embedded toplevel is deleted: its container goes too.
pub fn destroyed(top: *Widget) void {
    const app = top.app;
    const st = app.wmOf(top);
    const cid = st.embed_remote orelse return;
    st.embed_remote = null;
    name(app, top, false);
    var b: [24]u8 = undefined;
    _ = post(app, cid, &.{ "gone", idText(&b, cid) });
}

/// For focus.zig: the focus of a container of a toplevel of another
/// process is the keyboard of that toplevel. False for another container.
pub fn focus(c: *Widget, focused: bool) bool {
    const r = remoteOf(c) orelse return false;
    var b: [24]u8 = undefined;
    _ = post(c.app, r.tid, &.{ "focus", idText(&b, r.tid), if (focused) "1" else "0" });
    return true;
}

/// For focus.zig: a focus in the embedded toplevel while its app has no
/// keyboard asks the app of the container for it.
pub fn claim(top: *Widget) bool {
    const cid = top.app.wmOf(top).embed_remote orelse return false;
    var b: [24]u8 = undefined;
    _ = post(top.app, cid, &.{ "claim", idText(&b, cid) });
    return true;
}

/// For `event generate`: a key of the embedded toplevel while its app
/// has no keyboard goes to the app of the container.
pub fn key(top: *Widget, press: bool, keysym: u32) bool {
    const cid = top.app.wmOf(top).embed_remote orelse return false;
    var b1: [24]u8 = undefined;
    var b2: [16]u8 = undefined;
    const ks = std.fmt.bufPrint(&b2, "{d}", .{keysym}) catch unreachable;
    _ = post(top.app, cid, &.{ "key", idText(&b1, cid), if (press) "press" else "release", ks });
    return true;
}

fn measure(c: *Widget) void {
    const r = remoteOf(c) orelse return;
    layout.setReq(c, r.req orelse .{ .w = 200, .h = 200 });
}

/// The container has a size: the toplevel hears of it.
fn arrange(c: *Widget) void {
    const r = remoteOf(c) orelse return;
    if (c.geom.w <= 0 or c.geom.h <= 0) return;
    if (c.geom.w == r.sent.w and c.geom.h == r.sent.h) return;
    r.sent = .{ .w = c.geom.w, .h = c.geom.h };
    if (r.answering) return;
    var b1: [24]u8 = undefined;
    var b2: [16]u8 = undefined;
    var b3: [16]u8 = undefined;
    _ = post(c.app, r.tid, &.{ "size", idText(&b1, r.tid), sizeText(&b2, c.geom.w), sizeText(&b3, c.geom.h) });
}

/// The container is deleted: its toplevel goes too.
fn release(c: *Widget) void {
    const r = remoteOf(c) orelse return;
    if (!r.gone) {
        var b: [24]u8 = undefined;
        _ = post(c.app, r.tid, &.{ "lost", idText(&b, r.tid) });
    }
    layout.dropData(c, &manager);
    c.app.gpa.destroy(r);
}

/// The window of this app with the id, or null.
fn local(app: *App, id_text: []const u8) ?*Widget {
    const id = parseId(id_text) orelse return null;
    var vi = app.widgets.valueIterator();
    while (vi.next()) |p| if (idOf(p.*) == id and p.*.alive()) return p.*;
    return null;
}

fn parseSize(text: []const u8) ?geom.Size {
    var it = std.mem.tokenizeScalar(u8, text, ' ');
    const w = std.fmt.parseInt(i32, it.next() orelse return null, 10) catch return null;
    const h = std.fmt.parseInt(i32, it.next() orelse return null, 10) catch return null;
    if (w <= 0 or h <= 0) return null;
    return .{ .w = w, .h = h };
}

fn int(s: []const u8) i32 {
    return std.fmt.parseInt(i32, s, 10) catch 0;
}

/// A message of the other process (`embed` of the display). Gives the
/// answer, in memory of `a`.
pub fn message(app: *App, a: std.mem.Allocator, f: []const []const u8) []const u8 {
    if (f.len < 2) return "";
    const w = local(app, f[1]) orelse return "";
    handle(app, w, f);
    if (std.mem.eql(u8, f[0], "req")) {
        // The answer: the size of the container after a layout.
        const r = remoteOf(w) orelse return "";
        r.answering = true;
        defer r.answering = false;
        _ = app.frame(w.toplevel()) catch {};
        return std.fmt.allocPrint(a, "{d} {d}", .{ w.geom.w, w.geom.h }) catch "";
    }
    return "";
}

fn handle(app: *App, w: *Widget, f: []const []const u8) void {
    const eq = std.mem.eql;
    const verb = f[0];
    if (eq(u8, verb, "attach") and f.len == 3) {
        if (!@import("widgets/frame.zig").isContainer(w) or layout.hasContent(w)) return;
        const tid = parseId(f[2]) orelse return;
        layout.claim(w, &manager) catch return;
        const r = app.gpa.create(Remote) catch return;
        r.* = .{ .tid = tid };
        layout.setData(w, &manager, r);
        @import("testcmds.zig").remoteMapped(w, tid);
        w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        app.requestFrame();
    } else if (eq(u8, verb, "req") and f.len == 4) {
        const r = remoteOf(w) orelse return;
        r.req = .{ .w = int(f[2]), .h = int(f[3]) };
        w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        app.requestFrame();
    } else if (eq(u8, verb, "gone")) {
        const r = remoteOf(w) orelse return;
        r.gone = true;
        widget.destroy(w);
    } else if (eq(u8, verb, "claim")) {
        if (remoteOf(w) == null or !app.focus.window_focused) return;
        @import("focus.zig").set(app, w);
    } else if (eq(u8, verb, "key") and f.len == 4) {
        if (remoteOf(w) == null) return;
        const ks = std.fmt.parseInt(u32, f[3], 10) catch return;
        const target = app.keyTarget() orelse return;
        var ev: bind.WidgetEvent = .{ .type = if (eq(u8, f[2], "press")) .key_press else .key_release, .widget = target, .keysym = ks, .send_event = true };
        var ch: [1]u8 = undefined;
        if (ks >= 0x20 and ks < 0x7f) {
            ch[0] = @intCast(ks);
            ev.text = &ch;
        }
        bind.deliver(app, &ev);
    } else if (eq(u8, verb, "size") and f.len == 4) {
        const st = app.wmOf(w);
        if (st.embed_remote == null) return;
        st.remote_size = .{ .w = int(f[2]), .h = int(f[3]) };
        // The size holds at once, as `wm geometry` gives it; the next
        // frame gives the Configure event.
        if (st.remote_size.w > 0 and st.remote_size.h > 0) app.setTopSize(w, st.remote_size);
        w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
        app.requestFrame();
    } else if (eq(u8, verb, "focus") and f.len == 3) {
        if (app.wmOf(w).embed_remote == null) return;
        @import("focus.zig").embeddedTop(w, eq(u8, f[2], "1"));
    } else if (eq(u8, verb, "lost")) {
        const st = app.wmOf(w);
        if (st.embed_remote == null) return;
        st.embed_remote = null;
        widget.destroy(w);
    }
}
