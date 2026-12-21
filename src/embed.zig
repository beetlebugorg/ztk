//! A toplevel embedded in a container of the same app (`toplevel -use
//! [winfo id .f]` with `.f -container 1`), from the "-use" option of
//! toplevel.n and the tests of unixEmbed.test. The toplevel keeps its own
//! window, as the embedded window of X is a child window of the
//! container: its size is the size of the container, and its place is
//! the corner of the container, so `wm geometry` gives +0+0 and a move
//! of `wm geometry` does nothing. The container is the geometry manager
//! of the embedded toplevel: it requests the size that the toplevel
//! requests, or the size of `wm geometry` of the toplevel.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const geom = @import("base/geom.zig");
const layout = @import("layout.zig");
const widget = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget.Widget;

pub const manager: layout.Manager = .{
    .name = "embed",
    .measure = measure,
    .arrange = arrange,
    .forget = noop,
    .release = release,
    .has_content = hasContent,
};

fn noop(_: *Widget) void {}

pub fn topIn(c: *const Widget) ?*Widget {
    return @ptrCast(@alignCast(layout.dataOf(c, &manager) orelse return null));
}

fn hasContent(c: *const Widget) bool {
    return topIn(c) != null;
}

/// The size that the embedded toplevel asks of its container.
/// An empty toplevel with no size of its own asks for 200x200, the size
/// of an empty toplevel of Tk (unixEmbed.test 3.2).
pub fn want(top: *Widget) geom.Size {
    if (top.app.wmOf(top).geometry) |g| return g;
    if (!layout.hasContent(top) and top.req.w <= 1 and top.req.h <= 1) return .{ .w = 200, .h = 200 };
    return top.req;
}

fn measure(c: *Widget) void {
    const top = topIn(c) orelse return;
    // The toplevel can be measured after its container in a frame: its
    // size is made current first, or the container takes a stale size
    // for one frame and the toplevel is mapped at that size.
    layout.measureNow(top);
    layout.setReq(c, want(top));
}

/// The container has a new size: the embedded toplevel takes it.
fn arrange(c: *Widget) void {
    const top = topIn(c) orelse return;
    top.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
    // The toplevel can be in another app of the hub.
    top.app.requestFrame();
}

/// The container is deleted: the toplevel is no longer embedded.
fn release(c: *Widget) void {
    const top = topIn(c);
    if (top) |t| t.app.wmOf(t).embed = null;
    layout.dropData(c, &manager);
    // As in Tk, the toplevel goes away with its container (winfo-13.3).
    if (top) |t| if (c.life != .alive and !c.app.closing) widget.destroy(t);
}

/// Embeds `top` in the container `c`.
pub fn attach(top: *Widget, c: *Widget) !void {
    try layout.claim(c, &manager);
    layout.setData(c, &manager, top);
    top.app.wmOf(top).embed = c;
    @import("testcmds.zig").attach(top, widget.windowId(c));
    c.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// The embedded toplevel is deleted: its container lets go of it and is
/// deleted too, as on X11 and macOS (winfo.test 13.2).
pub fn destroyed(top: *Widget) void {
    const app = top.app;
    if (!top.isToplevel()) return;
    const st = app.wmOf(top);
    @import("xembed.zig").destroyed(top);
    const c = st.embed orelse return;
    st.embed = null;
    if (topIn(c) == top) {
        layout.dropData(c, &manager);
        c.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        c.app.requestFrame();
        // As in Tk, the container goes away with the window that it holds,
        // but stays when the app of that window ends (unixWm.test 50.3).
        // Tk on Windows keeps the container (winfo-13.2).
        const win32 = @import("std").mem.eql(u8, @import("wm.zig").windowingOf(c.app), "win32");
        if (!c.app.closing and !top.app.closing and !win32) widget.destroy(c);
    }
}

/// The container is deleted: the toplevel in it goes too (winfo.test 13.3).
pub fn containerDestroyed(c: *Widget) void {
    const top = topIn(c) orelse return;
    layout.dropData(c, &manager);
    top.app.wmOf(top).embed = null;
    widget.destroy(top);
}

/// For `App.fitTop`: the embedded toplevel gets the size of its
/// container, and a new request of the toplevel goes to the container.
/// Returns false for a toplevel that is not embedded.
pub fn fit(app: *App, top: *Widget) bool {
    const st = app.wmOf(top);
    if (st.embed_remote != null) return @import("xembed.zig").fit(app, top);
    const c = st.embed orelse return false;
    const w = want(top);
    if (w.w != st.last_req.w or w.h != st.last_req.h) {
        st.last_req = w;
        // The container keeps its size, and the toplevel gets a Configure
        // event with that size, as the window system gives it in Tk.
        if (top.cfg_geom.w > 1) top.cfg_geom.w = -1;
        c.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        c.app.requestFrame();
    }
    if (c.geom.w > 0 and c.geom.h > 0 and (c.geom.w != top.geom.w or c.geom.h != top.geom.h)) {
        app.setTopSize(top, .{ .w = c.geom.w, .h = c.geom.h });
        _ = layout.run(top);
    }
    return true;
}
