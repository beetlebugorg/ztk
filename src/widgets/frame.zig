//! The frame class. A frame has no content of its own. The command
//! `frame` makes the widget, then applies the options of the command line.
//! The option `-class` sets the class name at creation. The table of
//! specs gives `configure` and `cget`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const anim = @import("../anim.zig");
const options = @import("../options.zig");
const geom = @import("../base/geom.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;

/// The options of `wish`, in the order of `wish`. `-colormap`,
/// `-container`, `-visual`, and the highlight options are stored and have
/// no effect.
pub const specs = bgimage_specs[0..1].* ++ [_]Spec{
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
} ++ bgimage_specs[1..2].* ++ [_]Spec{
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0", .from_style = true, .style_prop = .border_width },
    .{ .name = "-class", .db_name = "class", .db_class = "Class", .type = .string, .default = "Frame", .create_only = true },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "flat", .from_style = true },
} ++ bgimage_specs[2..3].* ++ [_]Spec{
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#d9d9d9", .from_style = true, .style_prop = .background, .allow_empty = true },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-colormap", .db_name = "colormap", .db_class = "Colormap", .type = .string, .allow_empty = true, .create_only = true },
    .{ .name = "-container", .db_name = "container", .db_class = "Container", .type = .boolean, .default = "0", .create_only = true },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-height", .db_name = "height", .db_class = "Height", .type = .pixels, .default = "0" },
    .{ .name = "-highlightbackground", .db_name = "highlightBackground", .db_class = "HighlightBackground", .type = .color, .default = "#d9d9d9" },
    .{ .name = "-highlightcolor", .db_name = "highlightColor", .db_class = "HighlightColor", .type = .color, .default = "#000000" },
    .{ .name = "-highlightthickness", .db_name = "highlightThickness", .db_class = "HighlightThickness", .type = .pixels, .default = "0" },
    .{ .name = "-padx", .db_name = "padX", .db_class = "Pad", .type = .pixels, .default = "0" },
    .{ .name = "-pady", .db_name = "padY", .db_class = "Pad", .type = .pixels, .default = "0" },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .default = "0" },
    .{ .name = "-visual", .db_name = "visual", .db_class = "Visual", .type = .string, .allow_empty = true, .create_only = true },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .pixels, .default = "0" },
};

/// The background image of a frame and a toplevel of Tk 9 (TIP 262):
/// the photo in the area inside the border, at the center or tiled.
pub const bgimage_specs = [_]Spec{
    .{ .name = "-backgroundimage", .db_name = "backgroundImage", .db_class = "BackgroundImage", .type = .image, .allow_empty = true, .tk9 = true },
    .{ .name = "-bgimg", .type = .synonym, .target = "-backgroundimage", .tk9 = true },
    .{ .name = "-tile", .db_name = "tile", .db_class = "Tile", .type = .boolean, .default = "0", .tk9 = true },
};

pub const class: widget.Class = .{ .command = "frame", .tk_class = "Frame", .role = "group", .specs = &specs, .configured = configured, .measure = measure, .paint = paintBox };

fn paintBox(w: *widget.Widget, b: *scene.Builder) anyerror!void {
    try paint.box(w, b, anim.shown(w.app, w));
    try paintBgImage(w, b);
}

/// Draws `-backgroundimage` inside the highlight ring and the border:
/// tiled from the top left with `-tile`, else at the center and cut to
/// the area (DrawFrameBackground of generic/tkFrame.c at core-9-1-0).
pub fn paintBgImage(w: *widget.Widget, b: *scene.Builder) !void {
    if (!w.app.it.tcl9() or w.class.ttk) return;
    const label = @import("label.zig");
    const ph = label.photoNamed(w, "-backgroundimage") orelse return;
    const iw: i32 = @intCast(ph.logicalWidth());
    const ih: i32 = @intCast(ph.logicalHeight());
    if (iw <= 0 or ih <= 0) return;
    const bw = pixelsOf(w, "-highlightthickness") + pixelsOf(w, "-borderwidth");
    const area: geom.Rect = .{ .x = bw, .y = bw, .w = w.geom.w - 2 * bw, .h = w.geom.h - 2 * bw };
    if (area.w <= 0 or area.h <= 0) return;
    const st = anim.shown(w.app, w);
    b.pushClip(area);
    defer b.popClip();
    const tiled = if (options.maybe(w, "-tile")) |t| t.value == .boolean and t.value.boolean else false;
    if (tiled) {
        var y = area.y;
        while (y < area.y + area.h) : (y += ih) {
            var x = area.x;
            while (x < area.x + area.w) : (x += iw) try label.drawImage(b, w.app.atlas, ph, x, y, st.opacity, st.color);
        }
        // A test image logs each tile, a column at a time, as
        // DrawFrameBackground draws them.
        if (ph.tst != null) {
            var x = area.x;
            while (x < area.x + area.w) : (x += iw) {
                var ty = area.y;
                while (ty < area.y + area.h) : (ty += ih) testShown(w, ph, area, x, ty, iw, ih);
            }
        }
        return;
    }
    const x = if (area.w > iw) @divTrunc(w.geom.w - iw, 2) else bw - @divTrunc(iw - area.w, 2);
    const y = if (area.h > ih) @divTrunc(w.geom.h - ih, 2) else bw - @divTrunc(ih - area.h, 2);
    try label.drawImage(b, w.app.atlas, ph, x, y, st.opacity, st.color);
    if (ph.tst != null) testShown(w, ph, area, x, y, iw, ih);
}

/// Logs the part of a test image at `x`, `y` that `area` shows: the
/// event `display` of the test image type of the Tk test suite.
fn testShown(w: *widget.Widget, ph: *const @import("../image.zig").Photo, area: geom.Rect, x: i32, y: i32, iw: i32, ih: i32) void {
    const x0 = @max(x, area.x);
    const y0 = @max(y, area.y);
    const x1 = @min(x + iw, area.x + area.w);
    const y1 = @min(y + ih, area.y + area.h);
    if (x1 <= x0 or y1 <= y0) return;
    @import("../image.zig").testDisplay(w.app, ph, .{ x0 - x, y0 - y, x1 - x0, y1 - y0 });
}

/// Logs the event `get` of a test image that `-backgroundimage` names
/// now, as Tk_GetImage does when the option changes.
pub fn bgImageChanged(w: *widget.Widget, changed: []const usize) void {
    for (changed) |i| {
        if (!std.mem.eql(u8, w.class.specs[i].name, "-backgroundimage")) continue;
        @import("../image.zig").testUse(w.app, w.opts[i].text, "get");
    }
}

fn pixelsOf(w: *const widget.Widget, comptime name: []const u8) i32 {
    const slot = options.maybe(w, name) orelse return 0;
    const v = slot.value;
    return if (v == .pixels) @max(v.pixels, 0) else 0;
}

/// The size that `-width` and `-height` give.
fn measure(w: *widget.Widget) geom.Size {
    const wd = options.get(w, "-width").value;
    const ht = options.get(w, "-height").value;
    const sz: geom.Size = .{ .w = if (wd == .pixels) wd.pixels else 0, .h = if (ht == .pixels) ht.pixels else 0 };
    // FrameWorldChanged (generic/tkFrame.c, tag core-8-6-16) calls
    // Tk_GeometryRequest only when a size is above 0, so a size of 0 by 0
    // makes no request: the old request stays.
    if (sz.w <= 0 and sz.h <= 0) return w.req;
    return sz;
}

fn configured(w: *widget.Widget, changed: []const usize) ztcl.Error!void {
    try checkCreate(w, changed);
    bgImageChanged(w, changed);
    for (changed) |i| {
        if (std.mem.eql(u8, w.class.specs[i].name, "-class")) w.tk_class = w.opts[i].text;
    }
}

/// The classes of `visual`, with the shortest form of each name that
/// `wish` 8.6 accepts, and whether ztk can draw with it. The screen has
/// a TrueColor and a DirectColor visual of 24 bits, as an Xvfb screen.
const visual_classes = [_]struct { []const u8, usize, bool }{
    .{ "best", 1, true },        .{ "directcolor", 2, true },  .{ "grayscale", 1, false },
    .{ "greyscale", 1, false },  .{ "pseudocolor", 1, false }, .{ "staticcolor", 7, false },
    .{ "staticgray", 7, false }, .{ "staticgrey", 7, false },  .{ "truecolor", 1, true },
    .{ "default", 2, true },
};

/// Reports whether a value of `-screen` names the one display and its
/// screen 0: `:0`, or the display of `$env(DISPLAY)`, with an optional
/// `.0`.
fn isOwnScreen(it: *ztcl.Interp, v: []const u8) bool {
    const disp = displayPart(v) orelse return false;
    if (std.mem.eql(u8, disp, ":0")) return true;
    const env = (it.getVarQuiet("::env(DISPLAY)") catch null) orelse return false;
    const s = it.str(env) catch return false;
    const own = displayPart(s) orelse return false;
    return own.len > 0 and std.mem.eql(u8, disp, own);
}

/// Gives the display part of a screen name: the name without a final
/// `.N` after its colon. A screen other than 0 gives null.
fn displayPart(v: []const u8) ?[]const u8 {
    const colon = std.mem.lastIndexOfScalar(u8, v, ':') orelse return v;
    const dot = std.mem.lastIndexOfScalar(u8, v[colon..], '.') orelse return v;
    const screen = v[colon + dot + 1 ..];
    if (screen.len == 0) return v;
    for (screen) |c| if (c < '0' or c > '9') return v;
    if ((std.fmt.parseInt(u32, screen, 10) catch 1) != 0) return null;
    return v[0 .. colon + dot];
}

/// Checks the values of `-colormap`, `-visual`, and `-use` of a frame,
/// a labelframe, or a toplevel when it is made, with the messages and the
/// error codes of `wish` 8.6. A value names a window, a class of visual
/// with an optional depth, or a container: of this process (embed.zig),
/// or of another ztk process on the shared headless display (xembed.zig).
/// Any other `-use` is an error.
pub fn checkCreate(w: *widget.Widget, changed: []const usize) ztcl.Error!void {
    const it = w.app.it;
    for (changed) |i| {
        const name = w.class.specs[i].name;
        const v = w.opts[i].text;
        if (v.len == 0) continue;
        if (std.mem.eql(u8, name, "-colormap")) {
            if (std.mem.eql(u8, v, "new")) continue;
            if (w.app.find(v) == null) return options.failCode(it, "TK LOOKUP WINDOW", v, "bad window path name \"{s}\"", .{v});
        } else if (std.mem.eql(u8, name, "-container")) {
            if (isContainer(w)) {
                @import("../xembed.zig").container(w);
                @import("../testcmds.zig").container(w);
            }
        } else if (std.mem.eql(u8, name, "-screen")) {
            // There is one display with one screen. Its names are `:0`,
            // the name that `winfo screen` gives, and the display of
            // `$env(DISPLAY)`, the one that the process runs on, each
            // with the screen `.0` or none. Any other name fails with the
            // code TK DISPLAY CONNECT, as in wish. An empty name is the
            // default display (skipped above).
            if (!isOwnScreen(it, v))
                return it.failCode("TK DISPLAY CONNECT", "couldn't connect to display \"{s}\"", .{v});
        } else if (std.mem.eql(u8, name, "-visual")) {
            try checkVisual(w, v);
        } else if (std.mem.eql(u8, name, "-use")) {
            const id = parseTclInt(std.mem.trim(u8, v, " \t\n")) orelse return it.failCode("TCL VALUE NUMBER", "expected integer but got \"{s}\"", .{v});
            // A window of ztk with that id must be a container
            // (TkpUseWindow of unix/tkUnixEmbed.c), and a container cannot
            // go in another (CreateFrame of generic/tkFrame.c).
            if (windowOfId(w, id)) |target| {
                if (!isContainer(target)) {
                    // Tk on Windows asks the window, which is no container of Tk.
                    // Tk 9.1 gives it the code TK EMBED CONTAINER.
                    if (std.mem.eql(u8, @import("../wm.zig").windowingOf(w.app), "win32"))
                        return if (it.tcl9()) it.failCode("TK EMBED CONTAINER", "the window to use is not a Tk container", .{}) else it.fail("the window to use is not a Tk container", .{});
                    return it.failCode("TK EMBED CONTAINER", "window \"{s}\" doesn't have -container option set", .{target.path});
                }
                if (isContainer(w)) return it.failCode("TK FRAME CONTAINMENT", "windows cannot have both the -use and the -container option set", .{});
                if (w.isToplevel() and w.parent != null) {
                    @import("../embed.zig").attach(w, target) catch return error.OutOfMemory;
                    continue;
                }
            }
            // A container of another process on the shared display.
            if (w.isToplevel() and w.parent != null and !isContainer(w)) {
                if (try @import("../xembed.zig").attach(w, id)) continue;
            }
            // Tk on Windows names a window that does not exist (ztk#2400).
            if (std.mem.eql(u8, @import("../wm.zig").windowingOf(w.app), "win32"))
                return it.failCode("TK EMBED EXIST", "window \"{s}\" does not exist", .{v});
            return it.failCode("TK EMBED NO_TARGET", "couldn't create child of window \"{s}\"", .{v});
        }
    }
}

/// The window whose `winfo id` is `id`, or null.
/// The ids are unique in the process, so the window can be in another
/// app of the hub, such as the Tk of a child interpreter.
/// `-use ID` in the argv of a child interpreter (childapp.zig): the `.`
/// of the app of the child goes in the container ID of another app of
/// the hub. Gives false when ID is no such container.
pub fn useRoot(root: *widget.Widget, id: i64) ztcl.Error!bool {
    const target = windowOfId(root, id) orelse return false;
    if (target.app == root.app or !isContainer(target)) return false;
    try @import("../embed.zig").attach(root, target);
    return true;
}

/// The container of the id `id` for the `.` of a new child of the app
/// `parent`, or null.
pub fn containerOf(parent: *App, id: i64) ?*widget.Widget {
    const c = windowOfId(parent.root orelse return null, id) orelse return null;
    return if (c.alive() and isContainer(c)) c else null;
}

pub fn windowOfId(w: *const widget.Widget, id: i64) ?*widget.Widget {
    for (w.app.hub.apps.items) |app| {
        var vi = app.widgets.valueIterator();
        while (vi.next()) |p| {
            if (widget.windowId(p.*) == id) return p.*;
        }
    }
    return null;
}

pub fn isContainer(w: *const widget.Widget) bool {
    const s = options.maybe(w, "-container") orelse return false;
    return options.parseBool(s.text) orelse false;
}

fn checkVisual(w: *widget.Widget, v: []const u8) ztcl.Error!void {
    const it = w.app.it;
    if (v[0] == '.') {
        const from = w.app.find(v) orelse return options.failCode(it, "TK LOOKUP WINDOW", v, "bad window path name \"{s}\"", .{v});
        w.visual = visualOf(from);
        return;
    }
    // A value that starts with a digit is the id of a visual, as in
    // Tk_GetVisual of tkVisual.c (follows tkVisual.c, Tk_GetVisual,
    // core-8-6-16). The TrueColor visual has the id 0x21 of `winfo
    // visualid`, the DirectColor visual 0x22, and the TrueColor visual of
    // 32 bits 0x23.
    if (v[0] >= '0' and v[0] <= '9') {
        const id = parseTclInt(std.mem.trim(u8, v, " \t\n")) orelse return it.failCode("TK VALUE VISUALID", "bad X identifier for visual: \"{s}\"", .{v});
        w.visual = switch (id) {
            0x21 => .true_color,
            0x22 => .direct_color,
            0x23 => .true_color_32,
            else => return it.failCode("TK VISUAL INAPPROPRIATE", "couldn't find an appropriate visual", .{}),
        };
        return;
    }
    // The name of the class ends at a space or a digit: "truecolor24"
    // is the class truecolor with the depth 24.
    const end = std.mem.indexOfAny(u8, v, " \t\n0123456789") orelse v.len;
    const word = v[0..end];
    var found: ?bool = null;
    for (visual_classes) |c| {
        if (word.len >= c[1] and std.mem.startsWith(u8, c[0], word)) {
            found = c[2];
            break;
        }
    }
    const ok = found orelse return options.failCode(it, "TK LOOKUP VISUAL", v, "unknown or ambiguous visual name \"{s}\": class must be best, directcolor, grayscale, greyscale, pseudocolor, staticcolor, staticgray, staticgrey, truecolor, or default", .{v});
    const rest = std.mem.trim(u8, v[end..], " \t\n");
    if (rest.len > 0 and parseTclInt(rest) == null) return it.failCode("TCL VALUE INTEGER", "expected integer but got \"{s}\"", .{rest});
    if (!ok) return it.failCode("TK VISUAL INAPPROPRIATE", "couldn't find an appropriate visual", .{});
    // `best` and `default` give the default visual of the screen, the
    // TrueColor visual (rule (d) of `best` in Tk_GetVisual.3). TrueColor
    // with a depth of 32 or more is the visual of 32 bits.
    const depth = if (rest.len > 0) parseTclInt(rest).? else 0;
    w.visual = if (word.len >= 2 and std.mem.startsWith(u8, "directcolor", word)) .direct_color else if (depth >= 32 and std.mem.startsWith(u8, "truecolor", word)) .true_color_32 else .true_color;
}

/// The visual of the window W: the visual of its `-visual`, or else the
/// visual of its parent, and the TrueColor visual of 24 bits at the top.
pub fn visualOf(w: *const widget.Widget) widget.Visual {
    var cur: ?*const widget.Widget = w;
    while (cur) |c| : (cur = c.parent) if (c.visual != .inherit) return c.visual;
    return .true_color;
}

/// True when the window W has the DirectColor visual.
pub fn directColor(w: *const widget.Widget) bool {
    return visualOf(w) == .direct_color;
}

/// An integer as Tcl reads it: a sign, then decimal, 0x, 0o, or 0b.
pub fn parseTclInt(s: []const u8) ?i64 {
    return std.fmt.parseInt(i64, s, 0) catch null;
}
