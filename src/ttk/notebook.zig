//! `ttk::notebook`: a row of tabs over a client area, and one page for
//! each tab. The notebook is the geometry manager of its pages. Only the
//! page of the selected tab is mapped. It fills the client area inside the
//! `-padding` of the notebook and the `-padding` of its tab, and `-sticky`
//! places it there when it is smaller.
//!
//! A tab is `normal`, `disabled`, or `hidden`. A hidden tab has no place
//! in the row. The first tab that is added is selected. When the selected
//! tab is hidden or forgotten, the next tab that is not hidden is
//! selected, else the one before it. Each change of the selected tab
//! queues `<<NotebookTabChanged>>` as an idle callback, so it arrives
//! after the script that made the change, as in `wish`.
//!
//! The modern theme draws the tabs as text in the part `::tab`, the
//! selected tab in `::tab-selected`, the tab under the pointer in
//! `::tab-hover`, a disabled tab in `::tab-disabled`, a line under the
//! selected tab in `::indicator`, and the client area in `::client`. A tab
//! change slides the indicator from the old tab to the new one in 200 ms,
//! and the new page fades in over 150 ms: the notebook paints the color of
//! the client area over its page, from opaque to clear.
//!
//! The places of space (ztk#1070), as in the themes of Tk: the padding of
//! the style (`TNotebook { padding }`, `ttk::style configure TNotebook
//! -padding`) insets the tabs and the client area from the edge of the
//! notebook; the padding of the part `::tabs` (`-tabmargins`) is around
//! the row of tabs; and the border and the padding of `::client` inset
//! the page from the edge of the client area. With `justify-content:
//! center` the part `::tabs` centers the row, as the tab view of macOS
//! does; its background, when it has one, is the track behind the row;
//! and a negative `margin-bottom` moves the client area up under the row,
//! so the tabs sit on its top edge.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const label = @import("../widgets/label.zig");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const event = @import("../base/event.zig");
const flex = @import("../flex.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const anim = @import("../anim.zig");
const easing = @import("../base/easing.zig");
const layout = @import("../layout.zig");
const grid = @import("../grid.zig");
const focus = @import("../focus.zig");
const style_mod = @import("../style.zig");
const ttk_style = @import("style.zig");
const ttk_widgets = @import("widgets.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;

const s = ttk_widgets.s;

/// The options of `ttk::notebook`, in the order of `wish`.
const specs = [_]Spec{
    ttk_widgets.noEmpty(s("-width", "width", "Width", .pixels, "0")),
    ttk_widgets.noEmpty(s("-height", "height", "Height", .pixels, "0")),
    s("-padding", "padding", "Padding", .string, ""),
    ttk_widgets.takefocus,
    s("-cursor", "cursor", "Cursor", .cursor, ""),
    s("-style", "style", "Style", .string, ""),
    .{ .name = "-class", .type = .string, .allow_empty = true, .create_only = true },
};

const base: widget.Class = .{
    .command = "",
    .tk_class = "",
    .role = "tablist",
    .access = access,
    .focusable = true,
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .configured = configured,
    .measure = measureSelf,
    .paint = paintNotebook,
    .restyled = restyled,
    .overlay = paintOver,
    .subcommand = subcommand,
};

const subs = [_][]const u8{ "add", "configure", "cget", "forget", "hide", "identify", "index", "insert", "instate", "select", "state", "tab", "tabs" };
pub const class = ttk_widgets.derive(base, "ttk::notebook", "TNotebook", &specs, &subs, "*");

pub const TabState = enum { normal, disabled, hidden };

/// The tab options in the order of `tab`.
const tab_opts = [_][]const u8{ "-padding", "-sticky", "-state", "-text", "-image", "-compound", "-underline" };

const Tab = struct {
    w: *Widget,
    /// The texts of `-padding`, `-text`, `-image`, and `-compound`. Owned.
    padding: []u8 = &.{},
    text: []u8 = &.{},
    image: []u8 = &.{},
    compound: []u8 = &.{},
    pad: geom.Insets = .{},
    /// The sides in the order n, e, s, w: bit 0 is n.
    sticky: u4 = 0b1111,
    state: TabState = .normal,
    underline: i64 = -1,
    /// The text of `-underline` at 9.1, where it is an index such as
    /// `end-1`. Empty with no text of a script.
    underline_text: []u8 = &.{},
    /// The place of the tab in the row, from the last paint or layout.
    x: i32 = 0,
    y: i32 = 0,
    w_px: i32 = 0,
    h_px: i32 = 0,
};

const Data = struct {
    tabs: std.ArrayListUnmanaged(*Tab) = .empty,
    /// The `-textangle` of the tabs at the last restyle.
    angle: f64 = 0,
    current: ?usize = null,
    /// The tab under the pointer.
    hot: ?usize = null,
    /// The slide of the indicator: its shown place at the start, and the time.
    ind_from: [2]f32 = .{ 0, 0 },
    ind_start: i64 = 0,
    sliding: bool = false,
    /// True after the first paint of the indicator.
    ind_valid: bool = false,
    /// The start of the fade of the page.
    fade_start: i64 = 0,
    fading: bool = false,
    /// The events that wait for the idle callback.
    pending: u32 = 0,
    tab_part: paint.PartAnim = .{},
    /// The part of a tab that the small steps of the wheel or the touchpad
    /// add up to, positive toward the next tab.
    wheel_rest: f64 = 0,
};

fn data(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{};
    w.data = d;
}

fn freeTab(app: *App, t: *Tab) void {
    app.gpa.free(t.padding);
    app.gpa.free(t.text);
    app.gpa.free(t.image);
    app.gpa.free(t.compound);
    app.gpa.free(t.underline_text);
    app.gpa.destroy(t);
}

fn deinit(w: *Widget) void {
    const d = data(w);
    for (d.tabs.items) |t| freeTab(w.app, t);
    d.tabs.deinit(w.app.gpa);
    w.app.gpa.destroy(d);
    w.data = null;
}

fn configured(w: *Widget, _: []const usize) ztcl.Error!void {
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// The tabs that show. A tab with no text has the name of its page.
fn access(w: *Widget, a: std.mem.Allocator, d: *@import("../a11y.zig").Detail) anyerror!void {
    const nb = data(w);
    d.vertical = vertical(w);
    var size: usize = 0;
    for (nb.tabs.items) |t| size += @intFromBool(t.state != .hidden);
    var pos: usize = 0;
    for (nb.tabs.items, 0..) |t, i| {
        if (t.state == .hidden) continue;
        pos += 1;
        const cur = nb.current != null and nb.current.? == i;
        if (cur) d.active = d.items.items.len;
        const said = @import("../a11y.zig").getText(t.w, .name);
        try d.items.append(a, .{
            .key = t.w.path,
            .role = "tab",
            .name = if (t.text.len > 0) t.text else if (said.len > 0) said else t.w.name(),
            .rect = .{ .x = t.x, .y = t.y, .w = t.w_px, .h = t.h_px },
            .selected = cur,
            .disabled = t.state == .disabled,
            .pos = pos,
            .size = size,
        });
    }
}

// ---- Sizes ----

/// Parses a padding list of 1 to 4 screen distances: left, top, right, bottom.
fn parsePadding(it: *ztcl.Interp, app: *App, text: []const u8) ztcl.Error!geom.Insets {
    var v: [4]i32 = .{ 0, 0, 0, 0 };
    var n: usize = 0;
    var words = std.mem.tokenizeAny(u8, text, " \t\n");
    while (words.next()) |word| {
        if (n == 4) return it.fail("Wrong #elements in padding spec", .{});
        v[n] = options.parsePixels(word, app.scaling) orelse return it.fail("bad screen distance \"{s}\"", .{word});
        n += 1;
    }
    return switch (n) {
        0 => .{},
        1 => .{ .left = v[0], .top = v[0], .right = v[0], .bottom = v[0] },
        2 => .{ .left = v[0], .top = v[1], .right = v[0], .bottom = v[1] },
        3 => .{ .left = v[0], .top = v[1], .right = v[2], .bottom = v[1] },
        else => .{ .left = v[0], .top = v[1], .right = v[2], .bottom = v[3] },
    };
}

fn ownPadding(w: *Widget) geom.Insets {
    const t = options.get(w, "-padding").text;
    if (t.len == 0) return .{};
    return parsePadding(w.app.it, w.app, t) catch .{};
}

fn tabStyle(w: *Widget) style_mod.Style {
    return w.app.styles.compute(w, "tab", &w.style, w.app.env);
}

/// The inset of the tabs and the client area from the edge.
fn outer(w: *Widget) geom.Insets {
    w.app.ensureStyle(w);
    return paint.insets(&w.style);
}

/// The style of the part `::tabs`: the row of tabs.
fn tabsStyle(w: *Widget) style_mod.Style {
    w.app.ensureStyle(w);
    return w.app.styles.compute(w, "tabs", &w.style, w.app.env);
}

/// The margins of the row of tabs.
fn tabMargins(w: *Widget) geom.Insets {
    return tabsStyle(w).padding;
}

/// The side of the notebook that has the tabs, as `-tabposition` of
/// `ttk::style` gives it (TabPlacement of Tk's ttkNotebook.c). The CSS
/// form is the flex direction of the notebook and of `::tabs`:
/// `column` and `row` for n, `column-reverse` and `row` for s, `row` and
/// `column` for w, and `row-reverse` and `column` for e. The default is n.
const Side = enum { n, s, e, w };

fn side(w: *Widget) Side {
    w.app.ensureStyle(w);
    const dir = w.style.flex.direction;
    const td = tabsStyle(w).flex.direction;
    if (td == .column or td == .column_reverse) return if (dir == .row_reverse) .e else .w;
    return if (dir == .column_reverse) .s else .n;
}

fn vertical(w: *Widget) bool {
    const sd = side(w);
    return sd == .e or sd == .w;
}

/// The depth of the row of tabs from its edge: the height of a tab on
/// the side n or s, and the width of the widest tab on the side e or w.
fn rowDepth(w: *Widget) i32 {
    if (!vertical(w)) return rowHeight(w);
    const d = data(w);
    const st = tabStyle(w);
    const ins = paint.insets(&st);
    var m: i32 = 0;
    for (d.tabs.items) |t| {
        if (t.state != .hidden) m = @max(m, tabSize(w, t, &st, 0).w + ins.horizontal());
    }
    return m;
}

/// The depth of the band of the tabs from its edge of the notebook to
/// the client area: the row of tabs and its margins, less the negative
/// margin of `::tabs` on the side of the client area.
fn bandDepth(w: *Widget) i32 {
    const ts = tabsStyle(w);
    const o = outer(w);
    const p = ts.padding;
    const m = ts.flex.margin;
    const row = rowDepth(w);
    return switch (side(w)) {
        .n => @max(o.top + p.top, o.top + p.top + row + p.bottom + @min(m.bottom, 0)),
        .s => @max(o.bottom + p.bottom, o.bottom + p.bottom + row + p.top + @min(m.top, 0)),
        .w => @max(o.left + p.left, o.left + p.left + row + p.right + @min(m.right, 0)),
        .e => @max(o.right + p.right, o.right + p.right + row + p.left + @min(m.left, 0)),
    };
}

/// The inset of the page from the edge of the client area.
fn clientInsets(w: *Widget) geom.Insets {
    w.app.ensureStyle(w);
    const st = w.app.styles.compute(w, "client", &w.style, w.app.env);
    return paint.insets(&st);
}

/// The height of the row of tabs.
fn rowHeight(w: *Widget) i32 {
    w.app.ensureStyle(w);
    const st = tabStyle(w);
    const ins = paint.insets(&st);
    const deg = tabAngle(w);
    // The highest box of the turned texts and the images.
    var h: i32 = paint.lineHeight(w.app, st.font);
    for (data(w).tabs.items) |t| {
        if (t.state == .hidden) continue;
        if (deg == 0 and tabPhoto(w, t) == null) continue;
        h = @max(h, tabSize(w, t, &st, deg).h);
    }
    return h + ins.vertical();
}

/// A change of the `-textangle` of the tabs in the ttk styles lays out
/// the notebook again: the computed style does not hold it.
fn restyled(w: *Widget) void {
    const d = data(w);
    const deg = tabAngle(w);
    if (deg == d.angle) return;
    d.angle = deg;
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// The `-textangle` of the tabs in degrees, from `ttk::style configure
/// STYLE.Tab -textangle` (Tk 9.1), or 0.
fn tabAngle(w: *Widget) f64 {
    if (!w.app.it.tcl9()) return 0;
    const given = options.get(w, "-style").text;
    var buf: [256]u8 = undefined;
    const name = std.fmt.bufPrint(&buf, "{s}.Tab", .{if (given.len > 0) given else "TNotebook"}) catch return 0;
    const v = (ttk_style.lookup(w.app, name, "-textangle", 0) catch return 0) orelse return 0;
    const deg = std.fmt.parseFloat(f64, std.mem.trim(u8, v, " ")) catch return 0;
    if (!std.math.isFinite(deg)) return 0;
    return @mod(deg, 360);
}

/// The photo of the `-image` of a tab: the first element of the image
/// list, or null.
fn tabPhoto(w: *Widget, t: *const Tab) ?*const @import("../image.zig").Photo {
    if (t.image.len == 0) return null;
    return w.app.images.find(options.firstElement(w.app.it, t.image));
}

const tab_gap = 4;

/// How a tab shows its image and its text, by `-compound`: as in Tk, no
/// compound shows the image alone when the tab has one.
const TabShow = struct { image: bool, text: bool, side: u8 };

fn tabShow(w: *Widget, t: *const Tab) TabShow {
    const has = tabPhoto(w, t) != null;
    const c = t.compound;
    if (!has) return .{ .image = false, .text = true, .side = 0 };
    if (c.len == 0 or std.mem.eql(u8, c, "none") or std.mem.eql(u8, c, "image")) return .{ .image = true, .text = false, .side = 0 };
    if (std.mem.eql(u8, c, "text")) return .{ .image = false, .text = true, .side = 0 };
    return .{ .image = true, .text = true, .side = if (std.mem.eql(u8, c, "center")) 'c' else c[0] };
}

/// The size of the content of a tab: its text turned by `deg`, and its
/// image by `-compound`.
fn tabSize(w: *Widget, t: *const Tab, st: *const style_mod.Style, deg: f64) geom.Size {
    const show = tabShow(w, t);
    const txt = if (show.text) turnedText(w, t.text, st, deg) else geom.Size{};
    if (!show.image) return txt;
    const ph = tabPhoto(w, t).?;
    const img: geom.Size = .{ .w = @intCast(ph.logicalWidth()), .h = @intCast(ph.logicalHeight()) };
    if (!show.text) return img;
    return switch (show.side) {
        'l', 'r' => .{ .w = img.w + tab_gap + txt.w, .h = @max(img.h, txt.h) },
        't', 'b' => .{ .w = @max(img.w, txt.w), .h = img.h + tab_gap + txt.h },
        else => .{ .w = @max(img.w, txt.w), .h = @max(img.h, txt.h) },
    };
}

/// The size of the text of a tab, turned by `deg`.
fn turnedText(w: *Widget, text: []const u8, st: *const style_mod.Style, deg: f64) geom.Size {
    const size = paint.textSize(w.app, text, st.font);
    return if (deg == 0) size else paint.turnedSize(size, deg);
}

/// Sets the place of each tab, and returns the length of the row. The
/// row is on the side of `side`, at the start, the center, or the end of
/// that side by the `justify-content` of `::tabs`. On the side e or w
/// each tab keeps its width and touches the client area, as in Tk.
fn placeTabs(w: *Widget) i32 {
    const d = data(w);
    w.app.ensureStyle(w);
    const st = tabStyle(w);
    const ins = paint.insets(&st);
    const o = outer(w);
    const ts = tabsStyle(w);
    const p = ts.padding;
    const sd = side(w);
    const vert = sd == .e or sd == .w;
    const line = rowHeight(w);
    const depth = rowDepth(w);
    const deg = tabAngle(w);
    var len: i32 = 0;
    for (d.tabs.items) |t| {
        if (t.state == .hidden) continue;
        len += if (vert) line else tabSize(w, t, &st, deg).w + ins.horizontal();
    }
    // The start and the length of the side, along the row.
    const lo = if (vert) o.top + p.top else o.left + p.left;
    const room = if (vert) w.geom.h - o.vertical() - p.top - p.bottom else w.geom.w - o.horizontal() - p.left - p.right;
    const at0 = switch (ts.flex.justify) {
        .center => lo + @divTrunc(room - len, 2),
        .end => lo + room - len,
        else => lo,
    };
    // The edge of the row on the side of the client area.
    const near = switch (sd) {
        .n => o.top + p.top + depth,
        .s => w.geom.h - o.bottom - p.bottom - depth,
        .w => o.left + p.left + depth,
        .e => w.geom.w - o.right - p.right - depth,
    };
    var at: i32 = at0;
    for (d.tabs.items) |t| {
        const tw = tabSize(w, t, &st, deg).w + ins.horizontal();
        if (vert) {
            t.x = if (sd == .w) near - tw else near;
            t.y = at;
        } else {
            t.x = at;
            t.y = if (sd == .n) near - line else near;
        }
        if (t.state == .hidden) {
            t.w_px = 0;
            t.h_px = 0;
            continue;
        }
        t.w_px = tw;
        t.h_px = line;
        at += if (vert) line else tw;
    }
    return at - at0;
}

/// The box of the client area, which `::client` paints.
fn clientBox(w: *Widget) geom.Rect {
    const o = outer(w);
    const band = bandDepth(w);
    const W = w.geom.w;
    const H = w.geom.h;
    return switch (side(w)) {
        .n => .{ .x = o.left, .y = band, .w = W - o.horizontal(), .h = H - band - o.bottom },
        .s => .{ .x = o.left, .y = o.top, .w = W - o.horizontal(), .h = H - band - o.top },
        .w => .{ .x = band, .y = o.top, .w = W - band - o.right, .h = H - o.vertical() },
        .e => .{ .x = o.left, .y = o.top, .w = W - band - o.left, .h = H - o.vertical() },
    };
}

/// The area of the page: the client area inside its border and padding.
fn clientRect(w: *Widget) geom.Rect {
    const c = clientBox(w);
    const ins = clientInsets(w);
    return .{ .x = c.x + ins.left, .y = c.y + ins.top, .w = c.w - ins.horizontal(), .h = c.h - ins.vertical() };
}

fn reqSize(w: *Widget) geom.Size {
    const d = data(w);
    const pad = ownPadding(w);
    var cw: i32 = 0;
    var ch: i32 = 0;
    for (d.tabs.items) |t| {
        cw = @max(cw, widget.layoutWidth(t.w) + t.pad.horizontal());
        ch = @max(ch, t.w.req.h + t.pad.vertical());
    }
    const ow = options.get(w, "-width").value;
    const oh = options.get(w, "-height").value;
    if (ow == .pixels and ow.pixels > 0) cw = ow.pixels;
    if (oh == .pixels and oh.pixels > 0) ch = oh.pixels;
    const row = placeTabs(w);
    const o = outer(w);
    const ins = clientInsets(w);
    const tm = tabMargins(w);
    const band = bandDepth(w);
    const pw = cw + pad.horizontal() + ins.horizontal();
    const ph = ch + pad.vertical() + ins.vertical();
    return switch (side(w)) {
        .n => .{ .w = @max(pw, row + tm.horizontal()) + o.horizontal(), .h = ph + band + o.bottom },
        .s => .{ .w = @max(pw, row + tm.horizontal()) + o.horizontal(), .h = ph + band + o.top },
        .w => .{ .w = pw + band + o.right, .h = @max(ph, row + tm.vertical()) + o.vertical() },
        .e => .{ .w = pw + band + o.left, .h = @max(ph, row + tm.vertical()) + o.vertical() },
    };
}

fn measureSelf(w: *Widget) geom.Size {
    return reqSize(w);
}

fn measure(w: *Widget) void {
    layout.setReq(w, reqSize(w));
}

fn arrange(w: *Widget) void {
    const d = data(w);
    _ = placeTabs(w);
    const c = clientRect(w);
    const pad = ownPadding(w);
    for (d.tabs.items, 0..) |t, i| {
        const sel = d.current != null and d.current.? == i;
        if (!sel) {
            layout.setMapped(t.w, false);
            continue;
        }
        // The page is mapped even when the notebook has no room for it,
        // as Ttk_PlaceContent of Tk's ttkManager.c does.
        const cell: geom.Rect = .{
            .x = c.x + pad.left + t.pad.left,
            .y = c.y + pad.top + t.pad.top,
            .w = @max(1, c.w - pad.horizontal() - t.pad.horizontal()),
            .h = @max(1, c.h - pad.vertical() - t.pad.vertical()),
        };
        var r = cell;
        const n = t.sticky & 1 != 0;
        const e = t.sticky & 2 != 0;
        const so = t.sticky & 4 != 0;
        const we = t.sticky & 8 != 0;
        if (!(e and we)) {
            r.w = @min(widget.layoutWidth(t.w), cell.w);
            r.x = if (we) cell.x else if (e) cell.x + cell.w - r.w else cell.x + @divTrunc(cell.w - r.w, 2);
        }
        if (!(n and so)) {
            r.h = @min(t.w.req.h, cell.h);
            r.y = if (n) cell.y else if (so) cell.y + cell.h - r.h else cell.y + @divTrunc(cell.h - r.h, 2);
        }
        _ = layout.setGeomIn(w, t.w, r, w.mapped);
    }
}

fn indexOf(d: *const Data, c: *const Widget) ?usize {
    for (d.tabs.items, 0..) |t, i| if (t.w == c) return i;
    return null;
}

fn forgetManaged(c: *Widget) void {
    const w: *Widget = @ptrCast(@alignCast(c.manager_data orelse return));
    c.manager_data = null;
    if (w.data == null) return;
    const i = indexOf(data(w), c) orelse return;
    removeTab(w, i);
}

fn release(w: *Widget) void {
    if (w.data != null) {
        const d = data(w);
        while (d.tabs.items.len > 0) removeTab(w, d.tabs.items.len - 1);
    }
    layout.dropData(w, &manager);
}

fn hasContent(w: *const Widget) bool {
    if (layout.dataOf(w, &manager) == null) return false;
    return data(w).tabs.items.len > 0;
}

fn propagates(_: *const Widget) bool {
    return true;
}

pub const manager: layout.Manager = .{ .name = "notebook", .measure = measure, .arrange = arrange, .forget = forgetManaged, .release = release, .has_content = hasContent, .propagates = propagates, .container_of = containerWidget, .coexists = true };

/// The container of a pane: a pane can be a descendant of the parent of
/// the container, not only a child.
fn containerWidget(c: *const Widget) ?*Widget {
    return @ptrCast(@alignCast(c.manager_data orelse return null));
}

// ---- The selection ----

/// Queues `<<NotebookTabChanged>>` at the tail of the events, as
/// TtkSendVirtualEvent of Tk does: it comes before the idle callbacks, and
/// `update idletasks` sends none.
fn queueChanged(w: *Widget) void {
    @import("../dispatch.zig").queueVirtual(w, "<<NotebookTabChanged>>") catch {};
}

/// The shown place of the indicator: x and width.
fn indicatorAt(w: *Widget) [2]f32 {
    const d = data(w);
    const i = d.current orelse return .{ 0, 0 };
    const t = d.tabs.items[i];
    // The place and the length of the tab along the row.
    const to: [2]f32 = if (vertical(w)) .{ @floatFromInt(t.y), @floatFromInt(t.h_px) } else .{ @floatFromInt(t.x), @floatFromInt(t.w_px) };
    if (!d.sliding) return to;
    const app = w.app;
    const since = app.platform.nowUs() - d.ind_start;
    if (since >= slide_us or anim.reduced(app) or app.part_end) {
        if (since >= slide_us) d.sliding = false;
        return to;
    }
    app.anim_more = true;
    const lin = @as(f32, @floatFromInt(since)) / @as(f32, @floatFromInt(slide_us));
    app.notePartMove(d.ind_start, .{ .duration_ms = @intCast(@divTrunc(slide_us, 1000)), .timing = easing.Timing.ease_out }, lin);
    const p = easing.Timing.ease_out.eval(lin);
    return .{ d.ind_from[0] + (to[0] - d.ind_from[0]) * p, d.ind_from[1] + (to[1] - d.ind_from[1]) * p };
}

const slide_us: i64 = 200_000;
const fade_us: i64 = 150_000;

/// Selects tab `i`, or no tab. A change starts the slide and the fade and queues the event.
fn selectAt(w: *Widget, i: ?usize) void {
    const d = data(w);
    if (std.meta.eql(d.current, i)) return;
    setCurrent(w, i);
    // The new page is placed and mapped now, as NotebookPlaceContent in
    // SelectTab of Tk's ttkNotebook.c does, so `winfo ismapped` is 1
    // before the next layout pass.
    if (w.mapped) arrange(w);
    queueChanged(w);
}

/// Selects the next tab after the current one went away, or no tab. The next
/// layout pass maps the new page, as SelectNearestTab of Tk does.
fn selectNext(w: *Widget, i: ?usize) void {
    setCurrent(w, i);
    queueChanged(w);
}

fn setCurrent(w: *Widget, i: ?usize) void {
    const d = data(w);
    const app = w.app;
    const now = app.platform.nowUs();
    if (d.current != null and i != null and d.ind_valid and !anim.reduced(app)) {
        d.ind_from = indicatorAt(w);
        d.ind_start = now;
        d.sliding = true;
        d.fade_start = now;
        d.fading = true;
    } else {
        d.sliding = false;
        d.fading = false;
    }
    if (d.current) |old| if (old < d.tabs.items.len) layout.setMapped(d.tabs.items[old].w, false);
    d.current = i;
    if (i) |k| d.tabs.items[k].state = if (d.tabs.items[k].state == .hidden) .normal else d.tabs.items[k].state;
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// `selectAt` for a click, a key, and `select`: the page of before gets its
/// `<Unmap>` and the new page its `<Map>` at once, as in Tk (ztk#2518). A
/// binding can destroy the notebook.
fn showTab(w: *Widget, i: usize) void {
    const d = data(w);
    if (d.current == i) return;
    const old: ?*Widget = if (d.current) |k| (if (k < d.tabs.items.len) d.tabs.items[k].w else null) else null;
    const page = d.tabs.items[i].w;
    const shown = w.mapped and w.cfg_mapped;
    // The page of before is off the screen when its <Unmap> comes, and the
    // new page is not on it yet.
    if (shown) if (old) |o| {
        layout.setMapped(o, false);
        w.app.reportGeometry(o);
        if (!w.alive()) return;
    };
    selectAt(w, indexOf(d, page) orelse return);
    if (!shown) return;
    const now = d.current orelse return;
    if (now < d.tabs.items.len) w.app.reportGeometry(d.tabs.items[now].w);
}

/// The nearest normal tab to `i`: `i` itself, then after, then before.
fn nearest(d: *const Data, i: usize) ?usize {
    var k = i;
    while (k < d.tabs.items.len) : (k += 1) if (d.tabs.items[k].state == .normal) return k;
    k = @min(i, d.tabs.items.len);
    while (k > 0) : (k -= 1) if (d.tabs.items[k - 1].state == .normal) return k - 1;
    return null;
}

fn removeTab(w: *Widget, i: usize) void {
    const d = data(w);
    const t = d.tabs.orderedRemove(i);
    const c = t.w;
    if (c.manager == &manager) {
        c.manager = null;
        c.manager_data = null;
    }
    if (c.alive()) layout.setMapped(c, false);
    freeTab(w.app, t);
    d.hot = null;
    if (d.current) |cur| {
        if (cur == i) {
            d.current = null;
            d.sliding = false;
            const next = nearest(d, i);
            selectNext(w, next);
        } else if (cur > i) d.current = cur - 1;
    }
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// Gives a page that is no longer the current one its <Unmap> now, as in Tk.
/// A binding can destroy the notebook.
fn unmapNow(w: *Widget, page: *Widget) void {
    layout.setMapped(page, false);
    if (w.mapped and w.cfg_mapped) w.app.reportGeometry(page);
}

/// Hides or disables a tab. When it is the current tab, the nearest normal
/// tab is the current one, or none.
fn turnOff(w: *Widget, i: usize, state: TabState) void {
    const d = data(w);
    d.tabs.items[i].state = state;
    if (d.current != null and d.current.? == i) {
        const old = d.tabs.items[i].w;
        selectNext(w, nearest(d, i));
        unmapNow(w, old);
        if (!w.alive()) return;
    }
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

// ---- The paint ----

fn paintNotebook(w: *Widget, b: *scene.Builder) anyerror!void {
    const app = w.app;
    const st = anim.shown(app, w);
    try paint.box(w, b, st);
    const d = data(w);
    _ = placeTabs(w);
    const sd = side(w);
    const client = app.styles.compute(w, "client", &w.style, app.env);
    try paint.styledBox(b, clientBox(w), &client);
    // The track behind the row, as the segmented control of macOS has.
    const track = tabsStyle(w);
    if (track.background.a > 0) {
        var first: ?geom.Rect = null;
        var last: geom.Rect = .{};
        for (d.tabs.items) |t| {
            if (t.state == .hidden) continue;
            const r: geom.Rect = .{ .x = t.x, .y = t.y, .w = t.w_px, .h = t.h_px };
            first = if (first) |f| f.unite(r) else r;
            last = r;
        }
        if (first) |f| try paint.styledBox(b, f, &track);
    }
    const tab = paint.partStyle(w, "tab", &d.tab_part).style;
    const sel = app.styles.compute(w, "tab-selected", &w.style, app.env);
    const hov = app.styles.compute(w, "tab-hover", &w.style, app.env);
    const dis = app.styles.compute(w, "tab-disabled", &w.style, app.env);
    for (d.tabs.items, 0..) |t, i| {
        if (t.state == .hidden) continue;
        const cell: geom.Rect = .{ .x = t.x, .y = t.y, .w = t.w_px, .h = t.h_px };
        const ts: *const style_mod.Style = if (t.state == .disabled) &dis else if (d.current != null and d.current.? == i) &sel else if (d.hot != null and d.hot.? == i) &hov else &tab;
        // The margin of a tab insets its box in its cell, as the selected
        // segment of macOS sits inside the track.
        const m = ts.flex.margin;
        const r: geom.Rect = .{ .x = cell.x + m.left, .y = cell.y + m.top, .w = @max(cell.w - m.left - m.right, 1), .h = @max(cell.h - m.top - m.bottom, 1) };
        // A tab on the left edge of the page joins that edge in one
        // straight line, with no flare out past it (Q263).
        // The flare of a theme has the shape of a tab on top, so a tab
        // on the side e or w has none.
        if (ts.flare > 0 and (sd == .e or sd == .w)) {
            var flat = ts.*;
            flat.flare = 0;
            try paint.styledBox(b, r, &flat);
        } else if (ts.flare > 0 and r.x <= clientRect(w).x) {
            var flush = ts.*;
            flush.flare_no_left = true;
            try paint.styledBox(b, r, &flush);
        } else try paint.styledBox(b, r, ts);
        const ins = paint.insets(ts);
        const inner: geom.Rect = .{ .x = r.x + ins.left, .y = r.y + ins.top, .w = r.w - ins.horizontal(), .h = r.h - ins.vertical() };
        const deg = tabAngle(w);
        const show = tabShow(w, t);
        var text_r = inner;
        if (show.image) {
            const ph = tabPhoto(w, t).?;
            const iw: i32 = @intCast(ph.logicalWidth());
            const ih: i32 = @intCast(ph.logicalHeight());
            const all = tabSize(w, t, ts, deg);
            // The image and the text are one block in the center of the tab.
            const bx = inner.x + @divTrunc(inner.w - all.w, 2);
            const by = inner.y + @divTrunc(inner.h - all.h, 2);
            var ix = inner.x + @divTrunc(inner.w - iw, 2);
            var iy = inner.y + @divTrunc(inner.h - ih, 2);
            switch (if (show.text) show.side else 0) {
                'l' => {
                    ix = bx;
                    text_r = .{ .x = bx + iw + tab_gap, .y = inner.y, .w = all.w - iw - tab_gap, .h = inner.h };
                },
                'r' => {
                    ix = bx + all.w - iw;
                    text_r = .{ .x = bx, .y = inner.y, .w = all.w - iw - tab_gap, .h = inner.h };
                },
                't' => {
                    iy = by;
                    text_r = .{ .x = inner.x, .y = by + ih + tab_gap, .w = inner.w, .h = all.h - ih - tab_gap };
                },
                'b' => {
                    iy = by + all.h - ih;
                    text_r = .{ .x = inner.x, .y = by, .w = inner.w, .h = all.h - ih - tab_gap };
                },
                else => {},
            }
            try label.drawImage(b, app.atlas, ph, ix, iy, ts.opacity, ts.color);
        }
        if (!show.text) {} else if (deg != 0)
            try paint.labelTurned(w, b, text_r, t.text, ts, .center, .center, deg)
        else
            try paint.labelUnderline(w, b, text_r, t.text, ts, .center, .center, underlineOf(t));
    }
    if (d.current != null) {
        const ind = app.styles.compute(w, "indicator", &w.style, app.env);
        const at = indicatorAt(w);
        d.ind_valid = true;
        const th: i32 = 2;
        // The indicator is on the side of the tab next to the page.
        const t = d.tabs.items[d.current.?];
        const r: geom.Rect = switch (sd) {
            .n => .{ .x = num.pxRound(at[0]), .y = t.y + t.h_px - th, .w = num.pxRound(at[1]), .h = th },
            .s => .{ .x = num.pxRound(at[0]), .y = t.y, .w = num.pxRound(at[1]), .h = th },
            .w => .{ .x = t.x + t.w_px - th, .y = num.pxRound(at[0]), .w = th, .h = num.pxRound(at[1]) },
            .e => .{ .x = t.x, .y = num.pxRound(at[0]), .w = th, .h = num.pxRound(at[1]) },
        };
        try paint.styledBox(b, r, &ind);
    }
}

/// Paints the color of the client area over the new page, from opaque to clear.
fn paintOver(w: *Widget, b: *scene.Builder) anyerror!void {
    const d = data(w);
    if (!d.fading) return;
    const app = w.app;
    const since = app.platform.nowUs() - d.fade_start;
    if (since >= fade_us or anim.reduced(app) or app.part_end) {
        if (since >= fade_us) d.fading = false;
        return;
    }
    app.anim_more = true;
    const lin = @as(f32, @floatFromInt(since)) / @as(f32, @floatFromInt(fade_us));
    app.notePartMove(d.fade_start, .{ .duration_ms = @intCast(@divTrunc(fade_us, 1000)), .timing = easing.Timing.ease_out }, lin);
    const p = easing.Timing.ease_out.eval(lin);
    const client = app.styles.compute(w, "client", &w.style, app.env);
    var cover = client.background;
    if (cover.a == 0) cover = w.style.background;
    const c = clientRect(w);
    try b.box(c, .{ .fill = cover, .opacity = 1 - p });
}

/// The shown progress of the slide of the indicator, for the tests.
pub fn indicatorOf(w: *Widget) [2]f32 {
    return indicatorAt(w);
}

// ---- The subcommands ----

/// The index of a tab, as FindTabIndex and GetTabIndex of Tk's
/// generic/ttk/ttkNotebook.c read it: `@x,y`, `current`, an index, or a
/// page. `end` is the place after the last tab for `insert` and `index`,
/// and no tab for the other subcommands. At 9.1 each index of that place
/// is one, such as `end` or the count of the tabs.
fn tabArg(w: *Widget, it: *ztcl.Interp, v: Value, for_index: bool) ztcl.Error!usize {
    const d = data(w);
    const t = try it.str(v);
    if (std.mem.eql(u8, t, "end")) {
        if (for_index) return d.tabs.items.len;
        if (!it.tcl9()) return options.badManagedSpec(it, t);
    }
    if (std.mem.eql(u8, t, "current")) return d.current orelse tabNotFound(it, t);
    if (t.len > 0 and t[0] == '@') {
        var parts = std.mem.splitScalar(u8, t[1..], ',');
        const xs = parts.next() orelse "";
        const ys = parts.next() orelse "";
        if (std.fmt.parseInt(i32, xs, 10)) |x| {
            if (std.fmt.parseInt(i32, ys, 10)) |y| {
                return tabAt(w, x, y) orelse tabNotFound(it, t);
            } else |_| {}
        } else |_| {}
    }
    const i = try contentIndex(w, it, t, it.tcl9());
    if (i == d.tabs.items.len and !for_index) return it.failCode("TTK NOTEBOOK INDEX", "Tab index \"{s}\" out of bounds", .{t});
    return i;
}

/// The index of a page, as Ttk_GetContentIndexFromObj of Tk's
/// generic/ttk/ttkManager.c: an index of a tab, or the name of a page.
/// With `past` (9.1), the place after the last tab is an index too, and it
/// is the `end` of an index such as `end-1`.
fn contentIndex(w: *Widget, it: *ztcl.Interp, t: []const u8, past: bool) ztcl.Error!usize {
    const d = data(w);
    const n = d.tabs.items.len + @intFromBool(past);
    // Tk 9.1 reads the empty index as an index out of bounds.
    if (t.len == 0 and it.tcl9()) return it.failCode("TTK MANAGED INDEX", "Managed window index \"\" out of bounds", .{});
    if (std.fmt.parseInt(i64, t, 0)) |i| {
        if (i < 0 or i >= n) {
            // Tk 9 names the index as given, in quotes.
            if (it.tcl9()) return it.failCode("TTK MANAGED INDEX", "Managed window index \"{s}\" out of bounds", .{t});
            return it.failCode("TTK SLAVE INDEX", "Slave index {d} out of bounds", .{i});
        }
        return @intCast(i);
    } else |_| {}
    if (t.len > 0 and t[0] == '.') if (w.app.find(t)) |c| {
        return indexOf(d, c) orelse it.failCode(if (it.tcl9()) "TTK MANAGED MANAGER" else "TTK SLAVE MANAGER", "{s} is not managed by {s}", .{ t, w.path });
    };
    // Tk 9.1 reads end-1 and a large integer as an index too.
    if (it.tcl9()) if (options.managedIndex9(t, @as(i64, @intCast(n)) - 1)) |i| {
        if (i < 0 or i >= n) return it.failCode("TTK MANAGED INDEX", "Managed window index \"{s}\" out of bounds", .{t});
        return @intCast(i);
    };
    return options.badManagedSpec(it, t);
}

fn tabAt(w: *Widget, x: i32, y: i32) ?usize {
    const d = data(w);
    // The tabs have no place before the notebook is shown, as in `wish`.
    if (!w.mapped) return null;
    _ = placeTabs(w);
    for (d.tabs.items, 0..) |t, i| {
        if (t.state == .hidden) continue;
        if (x >= t.x and x < t.x + t.w_px and y >= t.y and y < t.y + t.h_px) return i;
    }
    return null;
}

fn setOwned(app: *App, slot: *[]u8, text: []const u8) !void {
    const copy = try app.gpa.dupe(u8, text);
    app.gpa.free(slot.*);
    slot.* = copy;
}

fn parseSticky(it: *ztcl.Interp, text: []const u8) ztcl.Error!u4 {
    var v: u4 = 0;
    for (text) |c| switch (c) {
        'n', 'N' => v |= 1,
        'e', 'E' => v |= 2,
        's', 'S' => v |= 4,
        'w', 'W' => v |= 8,
        ' ', ',' => {},
        else => return it.fail("Bad -sticky specification {s}", .{text}),
    };
    return v;
}

fn stickyText(a: std.mem.Allocator, v: u4) ![]const u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    if (v & 1 != 0) try out.append(a, 'n');
    if (v & 4 != 0) try out.append(a, 's');
    if (v & 2 != 0) try out.append(a, 'e');
    if (v & 8 != 0) try out.append(a, 'w');
    return out.items;
}

/// The index of a tab option from its name or a prefix of one name only.
fn optIndex(it: *ztcl.Interp, name: []const u8) ztcl.Error!usize {
    var found: ?usize = null;
    var hits: usize = 0;
    if (name.len > 0) for (tab_opts, 0..) |o, i| if (std.mem.startsWith(u8, o, name)) {
        found = i;
        hits += 1;
    };
    if (hits == 1) return found.?;
    return options.failCode(it, "TK LOOKUP OPTION", name, "unknown option \"{s}\"", .{name});
}

/// Reads the pairs of tab options of a script into `TabOptions`. A bad
/// pair gives an error before any change, so the tab stays as it was.
/// The strings are the strings of the script, valid for the command.
fn parseTabOpts(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!TabOptions {
    if (args.len % 2 != 0) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{try it.str(args[args.len - 1])});
    var o: TabOptions = .{};
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const k = try optIndex(it, try it.str(args[i]));
        const v = try it.str(args[i + 1]);
        switch (k) {
            0 => o.padding = .{ .insets = try parsePadding(it, w.app, v), .text = v },
            1 => o.sticky = try parseSticky(it, v),
            2 => {
                // The words have the order of the message of each level.
                const words: [3]TabState = if (it.tcl9()) .{ .disabled, .hidden, .normal } else .{ .normal, .disabled, .hidden };
                var names: [3][]const u8 = undefined;
                for (words, &names) |x, *nm| nm.* = @tagName(x);
                o.state = words[try ttk_style.pick(it, v, &names, "bad state")];
            },
            3 => o.text = v,
            4 => o.image = v,
            // 9.1 keeps the full word of a prefix, and 8.6 keeps the text.
            5 => if (v.len == 0) {
                o.compound = v;
            } else if (it.tcl9()) {
                const word = compound_words9[try ttk_style.pick(it, v, &compound_words9, "bad compound")];
                o.compound = if (word[0] == '"') "" else word;
            } else {
                _ = try ttk_style.pick(it, v, &compound_words, "bad compound");
                o.compound = v;
            },
            6 => if (it.tcl9()) {
                o.underline = options.index9(v, -1) orelse return it.fail("bad index \"{s}\": must be integer?[+-]integer?, end?[+-]integer?, or \"\"", .{v});
                o.underline_text = v;
            } else {
                o.underline = try options.intArg(it, args[i + 1]);
            },
            else => unreachable,
        }
    }
    return o;
}

const compound_words = [_][]const u8{ "none", "text", "image", "center", "top", "bottom", "left", "right" };
const compound_words9 = compound_words ++ [_][]const u8{"\"\""};

/// The index of the underlined character of a tab, or -1.
fn underlineOf(t: *const Tab) i64 {
    if (t.underline_text.len == 0) return t.underline;
    const n = std.unicode.utf8CountCodepoints(t.text) catch t.text.len;
    return options.index9(t.underline_text, @as(i64, @intCast(n)) - 1) orelse -1;
}

/// Sets the fields of `o` that are not null on the tab `t`.
fn applyTab(w: *Widget, t: *Tab, o: TabOptions) error{OutOfMemory}!void {
    const app = w.app;
    if (o.padding) |p| {
        try setOwned(app, &t.padding, p.text);
        t.pad = p.insets;
    }
    if (o.sticky) |v| t.sticky = v;
    if (o.text) |v| try setOwned(app, &t.text, v);
    if (o.image) |v| try setOwned(app, &t.image, v);
    if (o.compound) |v| try setOwned(app, &t.compound, v);
    if (o.underline) |v| {
        try setOwned(app, &t.underline_text, o.underline_text);
        t.underline = v;
    }
    if (o.state) |st| {
        if (st != .normal) {
            if (indexOf(data(w), t.w)) |idx| turnOff(w, idx, st) else t.state = st;
            if (!w.alive()) return;
        } else t.state = st;
    }
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

fn tabValue(it: *ztcl.Interp, t: *const Tab, k: usize) ztcl.Error!Value {
    const a = it.alloc();
    return switch (k) {
        0 => try options.numberList(it, .pixels, if (t.padding.len > 0) try a.dupe(u8, t.padding) else "0"),
        1 => .{ .str = try stickyText(a, t.sticky) },
        2 => .{ .str = @tagName(t.state) },
        3 => .{ .str = try a.dupe(u8, t.text) },
        4 => .{ .str = try a.dupe(u8, t.image) },
        5 => .{ .str = try a.dupe(u8, t.compound) },
        6 => if (t.underline_text.len > 0)
            .{ .str = try a.dupe(u8, t.underline_text) }
        else if (it.tcl9() and t.underline == -1) Value.empty else .{ .int = t.underline },
        else => unreachable,
    };
}

/// The widget of a path word of `add` or `insert`. A widget that is no
/// page yet and cannot be one gives the error of Tk here, before the
/// options are read.
fn pageArg(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!*Widget {
    const path = try it.str(v);
    const c = w.app.find(path) orelse return options.badWindow(it, path);
    if (indexOf(data(w), c) == null and !canManage(w, c)) return options.failMaintain(it, c.path, w.path);
    return c;
}

/// The message of Tk for an error of the native API.
fn tclError(w: *Widget, it: *ztcl.Interp, c: *Widget, e: Error) ztcl.Error {
    return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        error.CannotManage => options.failMaintain(it, c.path, w.path),
        error.NotAPage => it.failCode(if (it.tcl9()) "TTK MANAGED MANAGER" else "TTK SLAVE MANAGER", "{s} is not managed by {s}", .{ c.path, w.path }),
        error.NotANotebook, error.PageDisabled => it.fail("{s}: {s}", .{ w.path, @errorName(e) }),
    };
}

/// Makes `c` the page of a new tab at `at`.
fn manage(w: *Widget, c: *Widget, at: usize) ztcl.Error!*Tab {
    // The claim can fail, and the page then keeps its old manager.
    if (layout.dataOf(w, &manager) == null) {
        try layout.claim(w, &manager);
        layout.setData(w, &manager, w.data.?);
    }
    // A page has one manager, so it leaves another notebook too.
    if (c.manager) |m| if (m != &manager or c.manager_data != @as(?*anyopaque, w)) m.forget(c);
    const d = data(w);
    const t = try w.app.gpa.create(Tab);
    t.* = .{ .w = c };
    d.tabs.insert(w.app.gpa, at, t) catch |e| {
        w.app.gpa.destroy(t);
        return e;
    };
    if (d.current) |cur| if (cur >= at) {
        d.current = cur + 1;
    };
    c.manager = &manager;
    c.manager_data = w;
    layout.setMapped(c, false);
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    return t;
}

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const d = data(w);
    const name = try it.str(argv[1]);
    const a = it.alloc();
    if (std.mem.eql(u8, name, "add")) {
        if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} add window ?-option value ...?\"", .{w.path});
        const c = try pageArg(w, it, argv[2]);
        const o = try parseTabOpts(w, it, argv[3..]);
        add(w, c, o) catch |e| return tclError(w, it, c, e);
        return Value.empty;
    }
    if (std.mem.eql(u8, name, "insert")) {
        if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} insert index {s} ?-option value ...?\"", .{ w.path, if (it.tcl9()) "window" else "slave" });
        // The place is `end` or a tab (NotebookInsertCommand of Tk), and
        // the page is a window or the index of a tab.
        // Tk 9.1 reads the page first, and the place after the last tab is
        // an index for a new page.
        const src = try it.str(argv[3]);
        const place = try it.str(argv[2]);
        const last = std.mem.eql(u8, place, "end");
        var at = d.tabs.items.len;
        if (!last and !it.tcl9()) at = try contentIndex(w, it, place, false);
        const c = if (src.len > 0 and src[0] == '.')
            try pageArg(w, it, argv[3])
        else if (it.tcl9() and d.tabs.items.len > 0 and std.mem.eql(u8, src, "end"))
            d.tabs.items[d.tabs.items.len - 1].w
        else
            d.tabs.items[try contentIndex(w, it, src, false)].w;
        if (!last and it.tcl9()) at = try contentIndex(w, it, place, indexOf(d, c) == null);
        const o = try parseTabOpts(w, it, argv[4..]);
        insert(w, at, c, o) catch |e| return tclError(w, it, c, e);
        return Value.empty;
    }
    if (std.mem.eql(u8, name, "forget") or std.mem.eql(u8, name, "hide")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} tab\"", .{ w.path, name });
        const c = d.tabs.items[try tabArg(w, it, argv[2], false)].w;
        (if (name[0] == 'f') forget(w, c) else hide(w, c)) catch |e| return tclError(w, it, c, e);
        return Value.empty;
    }
    if (std.mem.eql(u8, name, "index")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} index tab\"", .{w.path});
        const t = try it.str(argv[2]);
        if (std.mem.eql(u8, t, "current")) return if (d.current) |c| .{ .int = @intCast(c) } else Value.empty;
        if (t.len > 0 and t[0] == '@') {
            var parts = std.mem.splitScalar(u8, t[1..], ',');
            const x = std.fmt.parseInt(i32, parts.next() orelse "", 10) catch return options.badManagedSpec(it, t);
            const y = std.fmt.parseInt(i32, parts.next() orelse "", 10) catch return options.badManagedSpec(it, t);
            return if (tabAt(w, x, y)) |i| .{ .int = @intCast(i) } else Value.empty;
        }
        return .{ .int = @intCast(try tabArg(w, it, argv[2], true)) };
    }
    if (std.mem.eql(u8, name, "select")) {
        if (argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} select ?tab?\"", .{w.path});
        if (argv.len == 2) return if (d.current) |c| .{ .str = d.tabs.items[c].w.path } else Value.empty;
        const c = d.tabs.items[try tabArg(w, it, argv[2], false)].w;
        // A disabled tab is not selected, with no error, as in wish.
        select(w, c) catch |e| switch (e) {
            error.PageDisabled => {},
            else => return tclError(w, it, c, e),
        };
        return Value.empty;
    }
    if (std.mem.eql(u8, name, "tab")) {
        if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tab tab ?-option ?value??...\"", .{w.path});
        const t = d.tabs.items[try tabArg(w, it, argv[2], false)];
        if (argv.len > 4) {
            const o = try parseTabOpts(w, it, argv[3..]);
            setTab(w, t.w, o) catch |e| return tclError(w, it, t.w, e);
            return Value.empty;
        }
        if (argv.len == 3) {
            var out: [tab_opts.len * 2]Value = undefined;
            for (tab_opts, 0..) |o, k| {
                out[2 * k] = .{ .str = o };
                out[2 * k + 1] = try tabValue(it, t, k);
            }
            return try ztcl.value.newList(a, &out);
        }
        return try tabValue(it, t, try optIndex(it, try it.str(argv[3])));
    }
    if (std.mem.eql(u8, name, "tabs")) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tabs \"", .{w.path});
        var out: std.ArrayListUnmanaged(Value) = .empty;
        for (d.tabs.items) |t| try out.append(a, .{ .str = t.w.path });
        return try ztcl.value.newList(a, out.items);
    }
    if (std.mem.eql(u8, name, "identify")) {
        if (argv.len != 4 and argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} identify ?what? x y\"", .{w.path});
        var what: usize = 0;
        if (argv.len == 5) {
            const words = [_][]const u8{ "element", "tab" };
            what = try ttk_style.pick(it, try it.str(argv[2]), &words, "bad option");
        }
        const x: i32 = @intCast(std.math.clamp(try it.int(argv[argv.len - 2]), -1 << 24, 1 << 24));
        const y: i32 = @intCast(std.math.clamp(try it.int(argv[argv.len - 1]), -1 << 24, 1 << 24));
        const i = tabAt(w, x, y) orelse return Value.empty;
        if (what == 1) return .{ .int = @intCast(i) };
        const st = tabStyle(w);
        const ins = paint.insets(&st);
        const t = d.tabs.items[i];
        const inside = x >= t.x + ins.left and x < t.x + t.w_px - ins.right and y >= t.y + ins.top and y < t.y + t.h_px - ins.bottom;
        return .{ .str = if (inside) "label" else "tab" };
    }
    return null;
}

// ---- The native API ----
//
// The calls of a notebook for Zig and for the C ABI. Each subcommand of
// Tcl that changes the notebook reads its words and calls one of them,
// so a script and the Zig API share one implementation.

/// The options of a tab. A null field keeps its value.
pub const TabOptions = struct {
    text: ?[]const u8 = null,
    state: ?TabState = null,
    /// The sides of the page area that the page sticks to: bit 0 is n,
    /// then e, s, w.
    sticky: ?u4 = null,
    /// The padding of the page, and its text as Tcl gives it back.
    padding: ?struct { insets: geom.Insets, text: []const u8 } = null,
    image: ?[]const u8 = null,
    compound: ?[]const u8 = null,
    underline: ?i64 = null,
    /// The index of `underline` as a script of 9.1 gives it.
    underline_text: []const u8 = "",
};

pub const Error = error{
    /// The widget is not a ttk::notebook.
    NotANotebook,
    /// The page is the notebook, a toplevel, or not inside the parent of
    /// the notebook.
    CannotManage,
    /// The widget is not a page of the notebook.
    NotAPage,
    /// The tab of the page is disabled.
    PageDisabled,
    OutOfMemory,
};

fn check(nb: *Widget) Error!*Data {
    if (nb.class != &class) return error.NotANotebook;
    return data(nb);
}

fn canManage(nb: *Widget, page: *Widget) bool {
    return !(page == nb or page.isToplevel() or !grid.isDescendant(nb, page.parent.?));
}

/// Adds `page` as the last page, with the tab `opts`. A page of the
/// notebook keeps its place, takes `opts`, and shows its tab again when
/// it was hidden. The first page with a normal tab is selected.
pub fn add(nb: *Widget, page: *Widget, opts: TabOptions) Error!void {
    const d = try check(nb);
    if (indexOf(d, page)) |i| {
        const t = d.tabs.items[i];
        try applyTab(nb, t, opts);
        // A binding on <Unmap> can destroy the page, or the notebook.
        if (!nb.alive()) return;
        const now = d.tabs.items[indexOf(d, page) orelse return];
        if (now.state == .hidden) now.state = .normal;
        return;
    }
    return insert(nb, d.tabs.items.len, page, opts);
}

/// Puts `page` at the place `at`, from 0: a new page, or a page of the
/// notebook that moves there.
pub fn insert(nb: *Widget, at: usize, page: *Widget, opts: TabOptions) Error!void {
    const d = try check(nb);
    if (indexOf(d, page)) |old| {
        const cur_w: ?*Widget = if (d.current) |cur| d.tabs.items[cur].w else null;
        const t = d.tabs.orderedRemove(old);
        d.tabs.insertAssumeCapacity(@min(at, d.tabs.items.len), t);
        if (cur_w) |cw| d.current = indexOf(d, cw);
        return applyTab(nb, t, opts);
    }
    if (!canManage(nb, page)) return error.CannotManage;
    const t = manage(nb, page, @min(at, d.tabs.items.len)) catch |e| return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => error.CannotManage,
    };
    try applyTab(nb, t, opts);
    if (!nb.alive()) return;
    const k = indexOf(d, page) orelse return;
    if (d.current == null and d.tabs.items[k].state == .normal) selectAt(nb, k);
}

/// Takes `page` out of the notebook. The widget stays, hidden.
pub fn forget(nb: *Widget, page: *Widget) Error!void {
    const d = try check(nb);
    const i = indexOf(d, page) orelse return error.NotAPage;
    const current = d.current == i;
    removeTab(nb, i);
    if (current) unmapNow(nb, page);
}

/// Hides the tab of `page`. `add` shows it again.
pub fn hide(nb: *Widget, page: *Widget) Error!void {
    const d = try check(nb);
    turnOff(nb, indexOf(d, page) orelse return error.NotAPage, .hidden);
}

/// Shows `page`, as a click on its tab does.
pub fn select(nb: *Widget, page: *Widget) Error!void {
    const d = try check(nb);
    const i = indexOf(d, page) orelse return error.NotAPage;
    if (d.tabs.items[i].state == .disabled) return error.PageDisabled;
    showTab(nb, i);
}

/// The page that shows, or null with no page.
pub fn selected(nb: *Widget) Error!?*Widget {
    const d = try check(nb);
    return if (d.current) |c| d.tabs.items[c].w else null;
}

/// The count of pages, with the hidden ones.
pub fn count(nb: *Widget) Error!usize {
    return (try check(nb)).tabs.items.len;
}

/// The place of `page`, from 0.
pub fn index(nb: *Widget, page: *Widget) Error!usize {
    return indexOf(try check(nb), page) orelse error.NotAPage;
}

/// The page at the place `i`, from 0, or null past the end.
pub fn pageAt(nb: *Widget, i: usize) Error!?*Widget {
    const d = try check(nb);
    return if (i < d.tabs.items.len) d.tabs.items[i].w else null;
}

/// Changes the tab of `page`: the fields of `opts` that are not null.
pub fn setTab(nb: *Widget, page: *Widget, opts: TabOptions) Error!void {
    const d = try check(nb);
    return applyTab(nb, d.tabs.items[indexOf(d, page) orelse return error.NotAPage], opts);
}

/// The text of the tab of `page`. Valid until the next change of the tab.
pub fn tabText(nb: *Widget, page: *Widget) Error![]const u8 {
    const d = try check(nb);
    return d.tabs.items[indexOf(d, page) orelse return error.NotAPage].text;
}

/// The state of the tab of `page`.
pub fn tabState(nb: *Widget, page: *Widget) Error!TabState {
    const d = try check(nb);
    return d.tabs.items[indexOf(d, page) orelse return error.NotAPage].state;
}

// ---- The bindings ----

/// The next tab from `i` in the direction `dir` that is not hidden or disabled.
fn step(d: *const Data, from: usize, dir: i32) ?usize {
    const n: i32 = @intCast(d.tabs.items.len);
    var k: i32 = @intCast(from);
    var tries: i32 = 0;
    while (tries < n) : (tries += 1) {
        k = @mod(k + dir, n);
        const t = d.tabs.items[@intCast(k)];
        if (t.state == .normal) return @intCast(k);
    }
    return null;
}

/// True when the wheel can change the tab: the notebook is not disabled
/// and has a normal tab that is not the current one.
fn turns(w: *const Widget) bool {
    const d = data(w);
    const cur = d.current orelse return false;
    return !w.state.disabled and (step(d, cur, 1) orelse cur) != cur;
}

/// Selects the tab `n` places on, back for a negative `n`. The count goes
/// over the disabled tabs too, around the ends, and stops at a normal tab.
fn turn(w: *Widget, n: i32) void {
    const d = data(w);
    if (n == 0) return;
    const dir: i32 = if (n < 0) -1 else 1;
    const cur: i32 = @intCast(d.current orelse return);
    const before = @mod(cur + n - dir, @as(i32, @intCast(d.tabs.items.len)));
    if (step(d, @intCast(before), dir)) |k| showTab(w, k);
}

/// Adds a part of a tab to the rest of the last steps, and turns by the
/// whole tabs. A step the other way starts at zero.
fn turnBy(w: *Widget, part: f64) void {
    const d = data(w);
    if (d.wheel_rest * part < 0) d.wheel_rest = 0;
    // The f32 delta of an event has an error, so 0.9999 is a whole tab.
    const sum = d.wheel_rest + part;
    const whole = @trunc(sum + std.math.copysign(@as(f64, 1e-4), sum));
    d.wheel_rest = sum - whole;
    turn(w, @intFromFloat(whole));
}

const Action = enum { press, motion, leave, step, cycle, mnemonic, activate, enter, wheel, touch };

/// `::ztk::priv::notebook action path ?args?`
fn cmdNotebook(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 3) return it.wrongArgs("::ztk::priv::notebook action window ?arg ...?");
    const act = std.meta.stringToEnum(Action, try it.str(argv[1])) orelse return it.fail("bad action", .{});
    const w = app.find(try it.str(argv[2])) orelse return Value.empty;
    if (w.class.paint != paintNotebook) return Value.empty;
    const d = data(w);
    switch (act) {
        .press, .motion => {
            if (argv.len < 5) return Value.empty;
            const x: i32 = @intCast(std.math.clamp(try it.int(argv[3]), -1 << 24, 1 << 24));
            const y: i32 = @intCast(std.math.clamp(try it.int(argv[4]), -1 << 24, 1 << 24));
            const i = tabAt(w, x, y);
            if (act == .motion) {
                if (!std.meta.eql(d.hot, i)) {
                    d.hot = i;
                    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
                }
                return Value.empty;
            }
            const k = i orelse return Value.empty;
            if (d.tabs.items[k].state == .disabled or w.state.disabled) return Value.empty;
            showTab(w, k);
            if (w.alive() and focus.accepts(w)) focus.set(app, w);
        },
        // `ttk::notebook::ActivateTab`: a click on tab N with no place. A
        // notebook with -takefocus 0 leaves the focus where it is.
        .activate => {
            if (argv.len < 4) return Value.empty;
            const k = try tabArg(w, it, argv[3], false);
            if (k >= d.tabs.items.len or d.tabs.items[k].state == .disabled or w.state.disabled) return Value.empty;
            showTab(w, k);
            if (w.alive() and focus.accepts(w)) focus.set(app, w);
        },
        .enter => app.notebook_wheel = .{ 0, 0 },
        .leave => {
            if (d.hot != null) {
                d.hot = null;
                w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
            }
        },
        .step, .cycle => {
            if (argv.len < 4 or w.state.disabled) return Value.empty;
            const dir: i32 = if (std.mem.eql(u8, try it.str(argv[3]), "-1")) -1 else 1;
            const cur = d.current orelse return Value.empty;
            if (step(d, cur, dir)) |k| showTab(w, k);
            if (act == .step and w.alive() and focus.accepts(w)) focus.set(app, w);
        },
        // The wheel of Tk 9.1: one tab for each 120 of the delta, or for
        // each 12 with Alt, and at least one. The small steps of a fine
        // wheel add up to one tab. Shift, the wheel across, does the same.
        // After 10 events in the notebook, only the axis with the most
        // events changes the tab, so a drift to the side has no effect.
        .wheel => {
            if (argv.len < 5) return Value.empty;
            const delta = std.fmt.parseFloat(f64, try it.str(argv[3])) catch return Value.empty;
            const state: u64 = @bitCast(try it.int(argv[4]));
            const mods: event.Mods = @bitCast(@as(u16, @truncate(state)));
            // A generated event has Alt and Meta in the bits of Tk.
            const alt = mods.mod1 or state & (3 << 16) != 0;
            const seen = &app.notebook_wheel;
            const axis = @intFromBool(mods.shift);
            seen[axis] +|= 1;
            const drift = seen[0] +| seen[1] > 10 and seen[axis] < seen[1 - axis];
            if (drift or !std.math.isFinite(delta) or !turns(w)) {
                // A step with no effect here scrolls a flex container.
                if (app.wheel_step) |to| {
                    if (app.wheel_alone) _ = flex.wheel(w, to.axis, to.px, to.fine);
                }
                return Value.empty;
            }
            const tabs_ = std.math.clamp(-delta / @as(f64, if (alt) 12 else 120), -1 << 24, 1 << 24);
            if (app.wheel_step != null) turnBy(w, tabs_) else turn(w, @intFromFloat(if (tabs_ < 0) @floor(tabs_) else @ceil(tabs_)));
        },
        // The touchpad of Tk 9.1 changes the tab with a scroll across. The
        // pixels add up: 100 of them are one step of a wheel.
        .touch => {
            if (argv.len < 4) return Value.empty;
            const v = try it.int(argv[3]);
            const dx: i16 = @truncate(v >> 16);
            const dy: i16 = @truncate(v);
            // A gesture down whose fingers drift changes no tab.
            const across = dx != 0 and turns(w) and !(app.in_touchpad and app.touch_axis == 2);
            if (across) turnBy(w, @as(f64, @floatFromInt(dx)) / 100);
            if (!app.in_touchpad or !app.wheel_alone) return Value.empty;
            if (!across) _ = flex.wheel(w, 0, -@as(f64, @floatFromInt(dx)), true);
            if (app.touch_axis != 1) _ = flex.wheel(w, 1, -@as(f64, @floatFromInt(dy)), true);
        },
        .mnemonic => {
            if (argv.len < 4) return Value.empty;
            const key = try it.str(argv[3]);
            if (key.len != 1) return Value.empty;
            for (d.tabs.items, 0..) |t, i| {
                const under = underlineOf(t);
                if (t.state != .normal or under < 0 or under >= t.text.len) continue;
                if (std.ascii.toLower(t.text[@intCast(under)]) == std.ascii.toLower(key[0])) {
                    showTab(w, i);
                    return .{ .int = 1 };
                }
            }
        },
    }
    return Value.empty;
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register("ttk::notebook", widget.classCommand(&class));
    try app.classes.put(app.gpa, "ttk::notebook", &class);
    try it.register("ztk::priv::notebook", cmdNotebook);
    _ = try it.eval(
        \\bind TNotebook <Enter> {::ztk::priv::notebook enter %W}
        \\bind TNotebook <MouseWheel> {::ztk::priv::notebook wheel %W %D %s}
        \\bind TNotebook <Shift-MouseWheel> {::ztk::priv::notebook wheel %W %D %s}
        \\bind TNotebook <TouchpadScroll> {::ztk::priv::notebook touch %W %D}
        \\bind TNotebook <Button-1> {::ztk::priv::notebook press %W %x %y}
        \\bind TNotebook <Motion> {::ztk::priv::notebook motion %W %x %y}
        \\bind TNotebook <Leave> {::ztk::priv::notebook leave %W}
        \\bind TNotebook <Key-Right> {::ztk::priv::notebook step %W 1}
        \\bind TNotebook <Key-Left> {::ztk::priv::notebook step %W -1}
        \\bind TNotebook <Control-Key-Tab> {::ztk::priv::notebook cycle %W 1}
        \\bind TNotebook <Control-Shift-Key-Tab> {::ztk::priv::notebook cycle %W -1}
        \\bind TNotebook <Control-Key-ISO_Left_Tab> {::ztk::priv::notebook cycle %W -1}
        \\bind TNotebook <Destroy> {::ttk::notebook::Cleanup %W}
        \\namespace eval ::ttk::notebook {}
        \\# The notebooks of each toplevel with traversal, in the order of the calls.
        \\proc ::ttk::notebook::enableTraversal {nb} {
        \\    variable TLNotebooks
        \\    set top [winfo toplevel $nb]
        \\    if {![info exists TLNotebooks($top)]} {
        \\        set TLNotebooks($top) {}
        \\        bind $top <Control-Key-Next> {+::ttk::notebook::TLCycleTab %W 1}
        \\        bind $top <Control-Key-Prior> {+::ttk::notebook::TLCycleTab %W -1}
        \\        bind $top <Control-Key-Tab> {+::ttk::notebook::TLCycleTab %W 1}
        \\        bind $top <Control-Shift-Key-Tab> {+::ttk::notebook::TLCycleTab %W -1}
        \\        bind $top <Control-Key-ISO_Left_Tab> {+::ttk::notebook::TLCycleTab %W -1}
        \\        bind $top <Alt-Key> {+::ttk::notebook::MnemonicActivation %W %K}
        \\    }
        \\    if {$nb ni $TLNotebooks($top)} {lappend TLNotebooks($top) $nb}
        \\}
        \\# The notebook of the focus, else the first one of the toplevel.
        \\proc ::ttk::notebook::ActiveNotebook {top} {
        \\    variable TLNotebooks
        \\    if {![info exists TLNotebooks($top)]} return
        \\    set f [focus]
        \\    foreach nb $TLNotebooks($top) {
        \\        if {![winfo exists $nb]} continue
        \\        if {$f eq $nb || [string first $nb. $f] == 0} {return $nb}
        \\    }
        \\    foreach nb $TLNotebooks($top) {if {[winfo exists $nb]} {return $nb}}
        \\}
        \\# The class binding of TNotebook cycles a notebook with the focus.
        \\proc ::ttk::notebook::TLCycleTab {w dir} {
        \\    set nb [ActiveNotebook [winfo toplevel $w]]
        \\    if {$nb ne "" && [focus] ne $nb} {::ztk::priv::notebook cycle $nb $dir}
        \\}
        \\proc ::ttk::notebook::MnemonicActivation {w key} {
        \\    variable TLNotebooks
        \\    set top [winfo toplevel $w]
        \\    if {![info exists TLNotebooks($top)]} return
        \\    foreach nb $TLNotebooks($top) {
        \\        if {[winfo exists $nb] && [::ztk::priv::notebook mnemonic $nb $key] eq "1"} return
        \\    }
        \\}
        \\# Selects a tab as a click on it does (Tk 9.1).
        \\proc ::ttk::notebook::ActivateTab {w tab} {
        \\    ::ztk::priv::notebook activate $w $tab
        \\}
        \\proc ::ttk::notebook::Cleanup {nb} {
        \\    variable TLNotebooks
        \\    set top [winfo toplevel $nb]
        \\    if {[info exists TLNotebooks($top)]} {
        \\        set TLNotebooks($top) [lsearch -all -inline -not -exact $TLNotebooks($top) $nb]
        \\    }
        \\}
    );
    // The level can change after the start, as on the web. A binding at 8.6
    // would keep the wheel from a flex container and from the toplevel.
    app.bindings.onlyNine("TNotebook", &.{ .enter, .mouse_wheel, .touchpad_scroll });
}

/// The error of a tab that does not exist: `Tab` in Tk 9.1.
fn tabNotFound(it: *ztcl.Interp, t: []const u8) ztcl.Error {
    if (it.tcl9()) return it.failCode("TTK NOTEBOOK TAB", "Tab '{s}' not found", .{t});
    return it.failCode("TTK NOTEBOOK TAB", "tab '{s}' not found", .{t});
}
