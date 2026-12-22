//! The widgets in the title bar of a window (`ztk::titlebar`), as the
//! unified toolbar of macOS. The command makes a frame, the bar, as a
//! child of the toplevel; pack, grid, place, and flex work in it as in any
//! frame. The backend puts the content of the window under the title bar
//! (`Platform.titlebarArea`) and gives the room of the bar: its height, at
//! least the height of the title bar of the system, and the room that the
//! parts of the system keep at the left and the right, such as the window
//! buttons of macOS.
//!
//! The layout pass gives the bar the top row of the toplevel between those
//! parts (`arrange`), with the height of the system or the requested
//! height of the bar, the larger, and the other content of the toplevel
//! goes below it (`height` is part of the extra insets of the toplevel).
//! After each layout `sync` gives the backend the requested height and the
//! boxes of the mapped children of the bar. A press on the bar outside
//! those boxes moves the window, and a double click there zooms or
//! minimizes it as the system does: the backend does it at the press,
//! before the event reaches the widgets.
//!
//! The bar has the manager "titlebar". `destroy`, or another manager,
//! ends it, and the backend gets the bar back.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const geom = @import("base/geom.zig");
const plat = @import("platform/platform.zig");
const layout = @import("layout.zig");
const widget = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget.Widget;
const titlebar = @import("titlebar.zig");

/// The state of the bar of one toplevel, in its `wm` state.
pub const State = struct {
    /// The frame in the title bar, or null.
    bar: ?*Widget = null,
    /// The room that the backend gave at the last `sync`.
    slots: plat.TitlebarSlots = .{},
    /// The hash of the area of the last `sync`, to send only a change.
    sent: u64 = 0,
};

/// The most boxes that the backend gets: the children of the bar.
const max_holes = 64;

/// The manager of the bar, for `winfo manager`. It places the bar from
/// the layout of the toplevel (`arrange`), so its functions do little.
const manager: layout.Manager = .{
    .name = "titlebar",
    .measure = noop,
    .arrange = noop,
    .forget = forget,
    .release = noop,
};

fn noop(_: *Widget) void {}

/// The toplevel of a bar.
fn topOf(bar: *Widget) ?*Widget {
    const top = bar.parent orelse return null;
    return if (top.class.is_toplevel) top else null;
}

/// The bar ends: destroy, or another manager. The backend gets its title
/// bar back.
fn forget(bar: *Widget) void {
    const top = topOf(bar) orelse return;
    const app = bar.app;
    const st = &app.wmOf(top).content;
    if (st.bar != bar) return;
    st.* = .{};
    bar.manager = null;
    if (app.winOf(top)) |win| _ = area(app, top, win, .{ .height = -1 });
    top.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// The bar of a toplevel, made at the first call. Null when the backend
/// cannot put widgets in its title bar.
pub fn barOf(app: *App, top: *Widget) ztcl.Error!?*Widget {
    const st = &app.wmOf(top).content;
    if (st.bar) |b| return b;
    if (!app.platform.hasTitlebarArea() and !titlebar.active(top)) return null;
    const win = app.winOf(top) orelse return null;
    var buf: [256]u8 = undefined;
    const name = if (top == app.root) ".titlebar" else std.fmt.bufPrint(&buf, "{s}.titlebar", .{top.path}) catch return error.OutOfMemory;
    // A widget of the script with that name stays: the bar gets a number.
    var n: u32 = 0;
    var path_buf: [280]u8 = undefined;
    var path = name;
    while (app.find(path) != null) : (n += 1) path = std.fmt.bufPrint(&path_buf, "{s}{d}", .{ name, n + 2 }) catch return error.OutOfMemory;
    _ = try app.it.evalWords(&.{ .{ .str = "frame" }, .{ .str = path }, .{ .str = "-class" }, .{ .str = "Titlebar" }, .{ .str = "-borderwidth" }, .{ .str = "0" }, .{ .str = "-highlightthickness" }, .{ .str = "0" } });
    const bar = app.find(path) orelse return null;
    bar.manager = &manager;
    st.bar = bar;
    st.slots = area(app, top, win, .{ .height = 0 });
    st.sent = 0;
    top.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    return bar;
}

/// The height of the bar of a toplevel, or 0 when it has none: the
/// height of the system or the requested height of the bar, the larger.
pub fn height(top: *Widget) i32 {
    const st = &top.app.wmOf(top).content;
    const bar = st.bar orelse return 0;
    if (titlebar.active(top)) return titlebar.height(top);
    return @max(@as(i32, @intFromFloat(@ceil(st.slots.height))), bar.req.h);
}

/// Gives the bar of a toplevel its box: the top row, between the parts
/// of the system.
pub fn arrange(top: *Widget) void {
    const st = &top.app.wmOf(top).content;
    const bar = st.bar orelse return;
    const sl = if (titlebar.active(top)) titlebar.slots(top) else st.slots;
    const left: i32 = @intFromFloat(@ceil(sl.left));
    const right: i32 = @intFromFloat(@ceil(sl.right));
    _ = layout.setGeom(bar, .{ .x = left, .y = 0, .w = @max(top.geom.w - left - right, 1), .h = @max(height(top), 1) }, true);
}

/// The height that the bar adds to the top inset of the toplevel: none
/// when the core draws the title bar, as the widgets are in its row.
pub fn insetHeight(top: *Widget) i32 {
    if (titlebar.active(top)) return 0;
    return height(top);
}

/// The room of the bar: from the core when it draws the title bar
/// (`titlebar.zig`, client-side decorations), else from the backend.
fn area(app: *App, top: *Widget, win: *plat.Window, a: plat.TitlebarArea) plat.TitlebarSlots {
    if (titlebar.active(top)) return if (a.height < 0) .{} else titlebar.slots(top);
    return app.platform.titlebarArea(win, a);
}

/// Clears the room of the parts of the system in the row of the bar, when
/// the backend draws them under the content (`TitlebarSlots.clear`), so
/// the buttons of the caption of Windows show there. When the bar shows a
/// material (`backdrop`), the room of the parts of the system shows the
/// same material, so the row has one fill: on macOS the window buttons
/// stand on it too. When the core draws the title bar, the buttons are its
/// own picture, and nothing clears their room.
pub fn paintSlots(top: *Widget, b: anytype) !void {
    const st = &top.app.wmOf(top).content;
    const bar = st.bar orelse return;
    if (titlebar.active(top)) return;
    const material = bar.style.backdrop;
    if (!st.slots.clear and material == .none) return;
    const m: @import("scene.zig").Material = if (material == .none) .titlebar else material;
    const h = height(top);
    const left: i32 = @intFromFloat(@ceil(st.slots.left));
    const right: i32 = @intFromFloat(@ceil(st.slots.right));
    if (left > 0) try b.hole(.{ .x = 0, .y = 0, .w = left, .h = h }, .{ 0, 0, 0, 0 }, m);
    if (right > 0) try b.hole(.{ .x = top.geom.w - right, .y = 0, .w = right, .h = h }, .{ 0, 0, 0, 0 }, m);
}

/// The boxes of the mapped children of the bar, in the window.
pub fn holes(bar: *Widget, out: []geom.Rect) []geom.Rect {
    var n: usize = 0;
    for (bar.children.items) |c| {
        if (n == out.len) break;
        if (!c.mapped or c.class.is_toplevel) continue;
        out[n] = .{ .x = bar.geom.x + c.geom.x, .y = bar.geom.y + c.geom.y, .w = c.geom.w, .h = c.geom.h };
        n += 1;
    }
    return out[0..n];
}

/// After a layout: gives the backend the requested height of the bar and
/// the boxes of its children, when they changed. A change of the room of
/// the bar lays out the toplevel again.
pub fn sync(app: *App, top: *Widget) void {
    const st = &app.wmOf(top).content;
    const bar = st.bar orelse return;
    if (!bar.alive()) return;
    const win = app.winOf(top) orelse return;
    var buf: [max_holes]geom.Rect = undefined;
    const hs = holes(bar, &buf);
    const want: f32 = @floatFromInt(bar.req.h);
    var hash = std.hash.Wyhash.init(1);
    hash.update(std.mem.asBytes(&want));
    hash.update(std.mem.sliceAsBytes(hs));
    const h = hash.final();
    if (h == st.sent) return;
    st.sent = h;
    const slots = area(app, top, win, .{ .height = want, .holes = hs });
    if (std.meta.eql(slots, st.slots)) return;
    st.slots = slots;
    top.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// After a resize of the window: the next `sync` asks the backend for the
/// room of the bar again, as the parts of the system can change with the
/// window, such as the buttons of the caption of Windows when it first
/// shows.
pub fn resized(app: *App, top: *Widget) void {
    app.wmOf(top).content.sent = 0;
}

/// `ztk::titlebar window`: the bar of the toplevel, made at the first call.
pub fn cmdTitlebar(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len != 2) return it.wrongArgs("ztk::titlebar window");
    const path = try it.str(argv[1]);
    const top = app.find(path) orelse return @import("options.zig").badWindow(it, path);
    if (!top.class.is_toplevel) return it.fail("\"{s}\" is not a toplevel", .{path});
    const bar = try barOf(app, top) orelse return it.failCode("ZTK TITLEBAR UNAVAILABLE", "the title bar of this platform takes no widgets", .{});
    return .{ .str = try it.alloc().dupe(u8, bar.path) };
}
