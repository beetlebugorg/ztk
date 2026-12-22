//! The `pack` geometry manager, from `pack.n`. A container has a packing
//! list. The layout walks the list in order and keeps a cavity: the
//! space that is still free. Each widget gets a parcel from one side of
//! the cavity. A widget on the top or the bottom gets the full width of
//! the cavity and its own height, and a widget on the left or the right
//! gets the full height and its own width. The parcel of a widget with
//! `-expand` also gets a share of the extra space of its axis: the space
//! that the rest of the list does not need, divided by the count of the
//! widgets in the rest of the list that expand on that axis. A widget on
//! the other axis that comes later limits the share, so that it keeps its
//! own size. The widget then fills its parcel or keeps its requested size
//! and sits at its anchor in the parcel, inside its external padding.
//! The requested size of the container is the size that the list needs.
//!
//! The old syntax of Tk 3, which Tk 8.6 still has: `pack append PARENT`,
//! `pack before WINDOW`, and `pack after WINDOW` take pairs of a window and
//! a list of words such as `{top padx 20 expand fill}`, and `pack unpack
//! WINDOW` forgets one window. `oldSyntax` turns each pair into a call of
//! `configure` with `-in`, `-before`, or `-after` and each option: the
//! words give the side, `expand`, the fill, the anchor (`frame`), and the
//! padding, where `padx 20` is 20 pixels in all, 10 on each side.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("base/num.zig");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const layout = @import("layout.zig");
const options = @import("options.zig");
const grid = @import("grid.zig");
const widget_mod = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget_mod.Widget;
const Value = ztcl.Value;

pub const Side = enum { top, bottom, left, right };
pub const Fill = packed struct(u2) { x: bool = false, y: bool = false };

/// The pack options of one widget.
pub const Entry = struct {
    in: *Widget,
    side: Side = .top,
    anchor: options.Anchor = .center,
    expand: bool = false,
    fill: Fill = .{},
    ipadx: i32 = 0,
    ipady: i32 = 0,
    padx: [2]i32 = .{ 0, 0 },
    pady: [2]i32 = .{ 0, 0 },
    /// True while pack manages the widget.
    managed: bool = false,
    /// True after the old syntax: the padding makes the parcel larger,
    /// and the widget sits at its anchor in the whole parcel.
    old_style: bool = false,
};

/// The packing list of a container.
pub const Container = struct {
    list: std.ArrayListUnmanaged(*Widget) = .empty,
    propagate: bool = true,
};

fn entryOf(w: *const Widget) ?*Entry {
    return @ptrCast(@alignCast(w.pack_data orelse return null));
}

fn containerOf(w: *const Widget) ?*Container {
    return @ptrCast(@alignCast(layout.dataOf(w, &manager) orelse return null));
}

/// The packing list of a container, oldest first, or empty.
pub fn order(w: *const Widget) []const *Widget {
    const c = containerOf(w) orelse return &.{};
    return c.list.items;
}

/// The side of a widget that pack manages, or null.
pub fn sideOf(w: *const Widget) ?Side {
    if (w.manager != &manager) return null;
    const e = entryOf(w) orelse return null;
    return if (e.managed) e.side else null;
}

fn ensureContainer(w: *Widget) !*Container {
    if (containerOf(w)) |c| return c;
    try layout.claim(w, &manager);
    const c = try w.app.gpa.create(Container);
    c.* = .{};
    layout.setData(w, &manager, c);
    return c;
}

fn hasContent(w: *const Widget) bool {
    const c = containerOf(w) orelse return false;
    return c.list.items.len > 0;
}

fn propagates(w: *const Widget) bool {
    const c = containerOf(w) orelse return true;
    return c.propagate;
}

fn vertical(s: Side) bool {
    return s == .top or s == .bottom;
}

/// The size of the parcel that a widget needs on one axis: its size, two
/// times its internal padding, and its external padding.
fn need(s: *const Widget, e: *const Entry, x_axis: bool) i32 {
    if (x_axis) return num.add(num.add(widget_mod.layoutWidth(s), num.px(2 * @as(i64, e.ipadx))), num.add(e.padx[0], e.padx[1]));
    return num.add(num.add(s.req.h, num.px(2 * @as(i64, e.ipady))), num.add(e.pady[0], e.pady[1]));
}

fn measure(w: *Widget) void {
    const c = containerOf(w) orelse return;
    if (!c.propagate or c.list.items.len == 0) return;
    // `used` is the space that the list has used on each axis. `most` is
    // the largest size on each axis that one widget needs with the space
    // that the widgets before it used across that axis.
    var used_w: i32 = 0;
    var used_h: i32 = 0;
    var most_w: i32 = 0;
    var most_h: i32 = 0;
    for (c.list.items) |s| {
        if (layout.styleHidden(s)) continue;
        const e = entryOf(s).?;
        if (vertical(e.side)) {
            most_w = @max(most_w, num.add(need(s, e, true), used_w));
            used_h = num.add(used_h, need(s, e, false));
        } else {
            most_h = @max(most_h, num.add(need(s, e, false), used_h));
            used_w = num.add(used_w, need(s, e, true));
        }
    }
    const ins = layout.insets(w);
    layout.setReq(w, .{
        .w = num.add(@max(most_w, used_w), ins.horizontal()),
        .h = num.add(@max(most_h, used_h), ins.vertical()),
    });
}

/// The extra space on one axis for a widget that expands, from the
/// position `start` of the list. `free` is the space of the cavity on
/// that axis.
fn expansion(list: []const *Widget, start: usize, free_in: i32, x_axis: bool) i32 {
    var free = free_in;
    var count: i32 = 0;
    var limit: i32 = free_in;
    for (list[start..]) |s| {
        if (layout.styleHidden(s)) continue;
        const e = entryOf(s).?;
        const own = need(s, e, x_axis);
        // A widget of this axis uses space. A widget of the other axis
        // must keep its own size on this axis.
        const same_axis = vertical(e.side) != x_axis;
        if (same_axis) {
            free -= own;
            if (e.expand) count += 1;
        } else if (count > 0) {
            limit = @min(limit, @divTrunc(free - own, count));
        }
    }
    if (count == 0) return 0;
    limit = @min(limit, @divTrunc(free, count));
    return @max(limit, 0);
}

fn arrange(w: *Widget) void {
    const c = containerOf(w) orelse return;
    const ins = layout.insets(w);
    var cx: i32 = ins.left;
    var cy: i32 = ins.top;
    var cw: i32 = @max(w.geom.w - ins.horizontal(), 0);
    var ch: i32 = @max(w.geom.h - ins.vertical(), 0);
    for (c.list.items, 0..) |s, i| {
        // A widget with `display: none` gets no space and is not mapped.
        if (layout.styleHidden(s)) {
            layout.setMapped(s, false);
            continue;
        }
        const e = entryOf(s).?;
        var px: i32 = undefined;
        var py: i32 = undefined;
        var pw: i32 = undefined;
        var ph: i32 = undefined;
        if (vertical(e.side)) {
            ph = need(s, e, false);
            if (e.expand) ph = num.add(ph, expansion(c.list.items, i, ch, false));
            ph = @min(ph, ch);
            ch -= ph;
            pw = cw;
            px = cx;
            if (e.side == .top) {
                py = cy;
                cy += ph;
            } else py = cy + ch;
        } else {
            pw = need(s, e, true);
            if (e.expand) pw = num.add(pw, expansion(c.list.items, i, cw, true));
            pw = @min(pw, cw);
            cw -= pw;
            ph = ch;
            py = cy;
            if (e.side == .left) {
                px = cx;
                cx += pw;
            } else px = cx + cw;
        }
        // The widget inside its parcel, inside its external padding. The
        // old syntax has no inset: the padding only makes the parcel larger.
        const inset_x: [2]i32 = if (e.old_style) .{ 0, 0 } else e.padx;
        const inset_y: [2]i32 = if (e.old_style) .{ 0, 0 } else e.pady;
        const room_w = pw - inset_x[0] - inset_x[1];
        const room_h = ph - inset_y[0] - inset_y[1];
        var sw = num.add(widget_mod.layoutWidth(s), num.px(2 * @as(i64, e.ipadx)));
        var sh = num.add(s.req.h, num.px(2 * @as(i64, e.ipady)));
        if (e.fill.x or sw > room_w) sw = room_w;
        if (e.fill.y or sh > room_h) sh = room_h;
        var x = px + inset_x[0];
        var y = py + inset_y[0];
        switch (e.anchor) {
            .n, .center, .s => x += @divTrunc(room_w - sw, 2),
            .ne, .e, .se => x += room_w - sw,
            .nw, .w, .sw => {},
        }
        switch (e.anchor) {
            .w, .center, .e => y += @divTrunc(room_h - sh, 2),
            .sw, .s, .se => y += room_h - sh,
            .nw, .n, .ne => {},
        }
        if (sw <= 0 or sh <= 0) {
            layout.setMapped(s, false);
            continue;
        }
        _ = layout.setGeomIn(w, s, .{ .x = x, .y = y, .w = sw, .h = sh }, w.mapped);
    }
}

fn unlink(c: *Container, s: *Widget) void {
    for (c.list.items, 0..) |x, i| if (x == s) {
        _ = c.list.orderedRemove(i);
        return;
    };
}

fn unlinkManaged(e: *Entry, s: *Widget) void {
    if (containerOf(e.in)) |c| {
        unlink(c, s);
        if (c.list.items.len == 0 and c.propagate) layout.noManagedChild(e.in);
    }
    e.in.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    e.managed = false;
}

/// Ends the management of a widget. Its options stay until it is packed
/// again, which starts from the defaults, or until it is deleted.
fn forgetWidget(s: *Widget) void {
    const e = entryOf(s) orelse return;
    if (e.managed) {
        if (containerOf(e.in)) |c| {
            unlink(c, s);
            if (c.list.items.len == 0 and c.propagate) layout.noManagedChild(e.in);
        }
        e.in.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        e.managed = false;
    }
    if (s.manager == &manager) s.manager = null;
    layout.unmapForgotten(s);
}

fn forgetAtDelete(s: *Widget) void {
    forgetWidget(s);
    dropData(s);
}

/// Frees the pack options of a widget.
pub fn dropData(s: *Widget) void {
    if (entryOf(s)) |e| {
        s.app.gpa.destroy(e);
        s.pack_data = null;
    }
}

fn release(w: *Widget) void {
    const c = containerOf(w) orelse return;
    for (c.list.items) |s| {
        entryOf(s).?.managed = false;
        s.manager = null;
        layout.setMapped(s, false);
    }
    c.list.deinit(w.app.gpa);
    w.app.gpa.destroy(c);
    layout.dropData(w, &manager);
}

pub const manager: layout.Manager = .{ .name = "pack", .measure = measure, .arrange = arrange, .forget = forgetAtDelete, .release = release, .has_content = hasContent, .propagates = propagates, .container_of = containerWidget, .has_foreign = hasForeign, .shares = true };

fn containerWidget(w: *const Widget) ?*Widget {
    const e = entryOf(w) orelse return null;
    return e.in;
}

// ---- The command ----

const sub_list = "configure, content, forget, info, propagate, or slaves";
/// Tk 9 leaves the old name `slaves` out of its messages, and still takes it.
const sub_list9 = "configure, content, forget, info, or propagate";
const subcommands = [_][]const u8{ "configure", "content", "forget", "info", "propagate", "slaves" };
const opt_names = [_][]const u8{ "-after", "-anchor", "-before", "-expand", "-fill", "-in", "-ipadx", "-ipady", "-padx", "-pady", "-side" };
const opt_list = "-after, -anchor, -before, -expand, -fill, -in, -ipadx, -ipady, -padx, -pady, or -side";
const side_words = [_][]const u8{ "top", "bottom", "left", "right" };
const anchor_words = [_][]const u8{ "n", "ne", "e", "se", "s", "sw", "w", "nw", "center" };

fn findWidget(it: *ztcl.Interp, app: *App, path: []const u8) ztcl.Error!*Widget {
    return app.find(path) orelse options.badWindow(it, path);
}

/// `pack option arg ?arg ...?`
pub fn command(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    app.segmentsChanged();
    if (argv.len < 3 and !(argv.len == 2 and (try it.str(argv[1])).len > 0 and (try it.str(argv[1]))[0] == '.')) {
        return it.wrongArgs("pack option arg ?arg ...?");
    }
    const first = try it.str(argv[1]);
    if (first.len > 0 and first[0] == '.') return configureCmd(it, app, argv[1..]);
    // Tk 9 has no old syntax: its names are bad subcommands there.
    if (!it.tcl9()) if (oldVerb(first)) |verb| return oldSyntax(it, app, verb, argv[2..]);
    const found = grid.findPrefix(void, &subcommands, first) orelse
        return options.failCode(it, "TCL LOOKUP INDEX option", first, "bad option \"{s}\": must be {s}", .{ first, if (it.tcl9()) sub_list9 else sub_list });
    if (found.ambiguous) return options.failCode(it, "TCL LOOKUP INDEX option", first, "ambiguous option \"{s}\": must be {s}", .{ first, if (it.tcl9()) sub_list9 else sub_list });
    const rest = argv[2..];
    switch (found.idx) {
        0 => {
            const s0 = try it.str(rest[0]);
            if (s0.len == 0 or s0[0] != '.') return options.failCode(it, "TK VALUE WINDOW_PATH", null, "bad argument \"{s}\": must be name of window", .{s0});
            return configureCmd(it, app, rest);
        },
        1, 5 => {
            if (rest.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"pack {s} window\"", .{subcommands[found.idx]});
            const w = try findWidget(it, app, try it.str(rest[0]));
            const a = it.alloc();
            const c = containerOf(w) orelse return Value.empty;
            const items = try a.alloc(Value, c.list.items.len);
            for (c.list.items, items) |s, *v| v.* = .{ .str = try a.dupe(u8, s.path) };
            return ztcl.value.wrapList(a, items);
        },
        2 => {
            // PACK_FORGET of tkPack.c passes over a name of no window, and
            // its result stays the message of the last such name, with the
            // code TCL_OK, as in wish 8.6 and 9.1.
            var result: Value = Value.empty;
            for (rest) |v| {
                const name = try it.str(v);
                const w = app.find(name) orelse {
                    result = .{ .str = try std.fmt.allocPrint(it.alloc(), "bad window path name \"{s}\"", .{name}) };
                    continue;
                };
                if (w.manager == &manager) {
                    forgetWidget(w);
                    w.forgotten = true;
                }
            }
            return result;
        },
        3 => {
            if (rest.len != 1) return it.wrongArgs("pack info window");
            const w = try findWidget(it, app, try it.str(rest[0]));
            const e = entryOf(w) orelse return options.failCode(it, "TK PACK NOT_PACKED", null, "window \"{s}\" isn't packed", .{w.path});
            if (!e.managed or w.manager != &manager) return options.failCode(it, "TK PACK NOT_PACKED", null, "window \"{s}\" isn't packed", .{w.path});
            return info(it, e);
        },
        4 => {
            if (rest.len < 1 or rest.len > 2) return it.wrongArgs("pack propagate window ?boolean?");
            const w = try findWidget(it, app, try it.str(rest[0]));
            if (rest.len == 1) return .{ .int = @intFromBool(if (containerOf(w)) |c| c.propagate else true) };
            const b = try grid.boolArg(it, rest[1]);
            const c = try ensureContainer(w);
            if (b and !c.propagate) try layout.checkShare(w, &manager, false, true);
            if (c.propagate != b) {
                c.propagate = b;
                w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            }
            return Value.empty;
        },
        else => unreachable,
    }
}

const OldVerb = enum { after, append, before, unpack };

/// The verb of the old syntax: `after` and `append` from 2 letters,
/// `before` and `unpack` from 1, as in Tk.
fn oldVerb(word: []const u8) ?OldVerb {
    if (word.len == 0) return null;
    const pre = struct {
        fn of(w: []const u8, full: []const u8, min: usize) bool {
            return w.len >= min and std.mem.startsWith(u8, full, w);
        }
    }.of;
    if (pre(word, "after", 2)) return .after;
    if (pre(word, "append", 2)) return .append;
    if (pre(word, "before", 1)) return .before;
    if (pre(word, "unpack", 1)) return .unpack;
    return null;
}

const old_words = "top, bottom, left, right, expand, fill, fillx, filly, padx, pady, or frame";

/// `pack append|before|after WINDOW ?window words ...?` and `pack unpack
/// WINDOW`. Each pair runs in order, so an error stops the pairs after it.
fn oldSyntax(it: *ztcl.Interp, app: *App, verb: OldVerb, args: []const Value) ztcl.Error!Value {
    if (verb == .unpack) {
        if (args.len != 1) return it.wrongArgs("pack unpack window");
        const w = try findWidget(it, app, try it.str(args[0]));
        if (w.manager == &manager) {
            forgetWidget(w);
            w.forgotten = true;
        }
        return Value.empty;
    }
    const first = try findWidget(it, app, try it.str(args[0]));
    // `before` and `after` place the windows next to a packed window.
    if (verb != .append) _ = try packedEntry(it, first);
    var anchor = first;
    var i: usize = 1;
    while (i < args.len) : (i += 2) {
        const path = try it.str(args[i]);
        if (i + 1 >= args.len) return it.failCode("TCL WRONGARGS", "wrong # args: window \"{s}\" should be followed by options", .{path});
        const w = try findWidget(it, app, path);
        const container = if (verb == .append) first else entryOf(first).?.in;
        if (w.isToplevel()) return it.fail("can't pack {s} inside {s}", .{ w.path, container.path });
        var o: Old = .{};
        oldWords(it, app, args[i + 1], &o) catch |err| {
            // A packed window keeps its place, with the defaults and the
            // words before the error, as in Tk.
            if (entryOf(w)) |e| if (e.managed and w.manager == &manager) {
                setOld(e, o);
                e.in.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            };
            return err;
        };
        // A window placed next to itself keeps its place and gets the words, as in Tk.
        if (w == anchor) {
            const e = entryOf(w).?;
            setOld(e, o);
            e.in.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            continue;
        }
        const place: Value = .{ .str = switch (verb) {
            .append => "-in",
            .before => if (anchor == first) "-before" else "-after",
            else => "-after",
        } };
        const cfg = [_]Value{ args[i], place, .{ .str = if (verb == .append) first.path else anchor.path } };
        _ = try configureCmd(it, app, &cfg);
        setOld(entryOf(w).?, o);
        // The next window of a `before` or `after` goes after this one.
        if (verb != .append) anchor = w;
    }
    return Value.empty;
}

/// The options of a list of old words. Each list starts from the defaults.
const Old = struct {
    side: Side = .top,
    expand: bool = false,
    fill: Fill = .{},
    anchor: options.Anchor = .center,
    padx: [2]i32 = .{ 0, 0 },
    pady: [2]i32 = .{ 0, 0 },
};

/// Reads a list of old words into `o`, word by word, so that `o` has the
/// words before an error.
fn oldWords(it: *ztcl.Interp, app: *App, list: Value, o: *Old) ztcl.Error!void {
    const words = try it.list(list);
    var k: usize = 0;
    while (k < words.len) : (k += 1) {
        const wd = try it.str(words[k]);
        const pre = struct {
            fn of(w: []const u8, full: []const u8) bool {
                return w.len > 0 and std.mem.startsWith(u8, full, w);
            }
        }.of;
        if (std.mem.eql(u8, wd, "fill")) {
            o.fill = .{ .x = true, .y = true };
        } else if (std.mem.eql(u8, wd, "fillx")) {
            o.fill.x = true;
        } else if (std.mem.eql(u8, wd, "filly")) {
            o.fill.y = true;
        } else if (std.mem.eql(u8, wd, "padx") or std.mem.eql(u8, wd, "pady")) {
            k += 1;
            if (k >= words.len) return it.failCode("TCL WRONGARGS", "wrong # args: \"{s}\" option must be followed by screen distance", .{wd});
            const n = try grid.parsePad1(it, app, try it.str(words[k]), "pad");
            const half = @divFloor(n, 2);
            const pair: [2]i32 = .{ half, n - half };
            if (wd[3] == 'x') o.padx = pair else o.pady = pair;
        } else if (wd.len >= 2 and std.mem.startsWith(u8, "frame", wd)) {
            k += 1;
            if (k >= words.len) return it.failCode("TCL WRONGARGS", "wrong # args: \"frame\" option must be followed by anchor point", .{});
            const text = try it.str(words[k]);
            const a = options.anchorIndex(text) orelse return options.failCode(it, "TCL LOOKUP INDEX anchor", text, "bad anchor \"{s}\": must be n, ne, e, se, s, sw, w, nw, or center", .{text});
            o.anchor = @fromBackingInt(@intCast(a));
        } else if (pre(wd, "expand")) {
            o.expand = true;
        } else if (for (side_words, 0..) |sw, n| {
            if (pre(wd, sw)) break n;
        } else null) |n| {
            o.side = @fromBackingInt(@intCast(n));
        } else return it.fail("bad option \"{s}\": should be " ++ old_words, .{wd});
    }
}

fn setOld(e: *Entry, o: Old) void {
    e.side = o.side;
    e.expand = o.expand;
    e.fill = o.fill;
    e.anchor = o.anchor;
    e.padx = o.padx;
    e.pady = o.pady;
    e.ipadx = 0;
    e.ipady = 0;
    e.old_style = true;
}

fn info(it: *ztcl.Interp, e: *const Entry) ztcl.Error!Value {
    const a = it.alloc();
    const fill = if (e.fill.x and e.fill.y) "both" else if (e.fill.x) "x" else if (e.fill.y) "y" else "none";
    const items = [_]Value{
        .{ .str = "-in" },     .{ .str = try a.dupe(u8, e.in.path) },
        .{ .str = "-anchor" }, .{ .str = anchor_words[@backingInt(e.anchor)] },
        .{ .str = "-expand" }, .{ .int = @intFromBool(e.expand) },
        .{ .str = "-fill" },   .{ .str = fill },
        .{ .str = "-ipadx" },  .{ .int = e.ipadx },
        .{ .str = "-ipady" },  .{ .int = e.ipady },
        .{ .str = "-padx" },   try grid.padValue(a, e.padx),
        .{ .str = "-pady" },   try grid.padValue(a, e.pady),
        .{ .str = "-side" },   .{ .str = side_words[@backingInt(e.side)] },
    };
    return ztcl.value.newList(a, &items);
}

/// The fill of `-fill`, as its word.
pub const FillMode = enum { none, x, y, both };

/// The options of `pack configure` for one window, in typed form: the
/// options of `types.Pack` of the API, with widgets in place of handles.
/// `padx` alone is both sides; with `padx_right`, `padx` is the left side.
pub const Options = struct {
    side: ?Side = null,
    fill: ?FillMode = null,
    expand: ?bool = null,
    anchor: ?options.Anchor = null,
    padx: ?i32 = null,
    padx_right: ?i32 = null,
    pady: ?i32 = null,
    pady_bottom: ?i32 = null,
    ipadx: ?i32 = null,
    ipady: ?i32 = null,
    in_: ?*Widget = null,
    before: ?*Widget = null,
    after: ?*Widget = null,
};

/// The options of a command after their checks.
pub const Opts = struct {
    after: ?*Widget = null,
    before: ?*Widget = null,
    in: ?*Widget = null,
    anchor: ?options.Anchor = null,
    expand: ?bool = null,
    fill: ?Fill = null,
    ipadx: ?i32 = null,
    ipady: ?i32 = null,
    padx: ?[2]i32 = null,
    pady: ?[2]i32 = null,
    side: ?Side = null,
};

fn packedEntry(it: *ztcl.Interp, w: *Widget) ztcl.Error!*Entry {
    const e = entryOf(w) orelse return options.failCode(it, "TK PACK NOT_PACKED", null, "window \"{s}\" isn't packed", .{w.path});
    if (!e.managed or w.manager != &manager) return options.failCode(it, "TK PACK NOT_PACKED", null, "window \"{s}\" isn't packed", .{w.path});
    return e;
}

fn parseOpts(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Options {
    var o: Options = .{};
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const name = try it.str(args[i]);
        if (i + 1 >= args.len) return it.fail("extra option \"{s}\" (option with no value?)", .{name});
        const found = grid.findPrefix(void, &opt_names, name) orelse
            return it.fail("bad option \"{s}\": must be " ++ opt_list, .{name});
        if (found.ambiguous) return it.fail("bad option \"{s}\": must be " ++ opt_list, .{name});
        const v = args[i + 1];
        const text = try it.str(v);
        switch (found.idx) {
            0, 2 => {
                const other = try findWidget(it, app, text);
                _ = try packedEntry(it, other);
                if (found.idx == 0) o.after = other else o.before = other;
            },
            1 => {
                const k = options.anchorIndex(text) orelse return options.failCode(it, "TCL LOOKUP INDEX anchor", text, "bad anchor \"{s}\": must be n, ne, e, se, s, sw, w, nw, or center", .{text});
                o.anchor = @fromBackingInt(@intCast(k));
            },
            3 => o.expand = try grid.boolArg(it, v),
            4 => {
                o.fill = std.meta.stringToEnum(FillMode, text) orelse return it.failCode("TK VALUE FILL", "bad fill style \"{s}\": must be none, x, y, or both", .{text});
            },
            5 => o.in_ = try findWidget(it, app, text),
            6 => o.ipadx = try grid.parsePad1(it, app, text, "ipadx"),
            7 => o.ipady = try grid.parsePad1(it, app, text, "ipady"),
            8 => {
                const p = try grid.parsePad(it, app, v);
                o.padx = p[0];
                o.padx_right = p[1];
            },
            9 => {
                const p = try grid.parsePad(it, app, v);
                o.pady = p[0];
                o.pady_bottom = p[1];
            },
            10 => {
                const k = for (side_words, 0..) |wd, k| {
                    if (std.mem.eql(u8, wd, text)) break k;
                } else return options.failCode(it, "TCL LOOKUP INDEX side", text, "bad side \"{s}\": must be {s}", .{ text, if (it.tcl9()) "bottom, left, right, or top" else "top, bottom, left, or right" });
                o.side = @fromBackingInt(@intCast(k));
            },
            else => unreachable,
        }
    }
    return o;
}

fn configureCmd(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Value {
    var n: usize = 0;
    while (n < args.len) : (n += 1) {
        const s = try it.str(args[n]);
        if (s.len == 0 or s[0] != '.') break;
    }
    if (n == 0) {
        if (args.len == 0) return it.wrongArgs("pack option arg ?arg ...?");
        return options.failCode(it, "TK VALUE WINDOW_PATH", null, "bad argument \"{s}\": must be name of window", .{try it.str(args[0])});
    }
    const words = args[0..n];
    for (words) |wd| {
        const w = try findWidget(it, app, try it.str(wd));
        if (w.isToplevel()) return options.failCode(it, "TK GEOMETRY TOPLEVEL", null, "can't pack \"{s}\": it's a top-level window", .{w.path});
    }
    const o = try lower(it, try parseOpts(it, app, args[n..]));
    // The place in the list: after or before a packed widget, or at the end.
    var anchor_widget: ?*Widget = o.after orelse o.before;
    var after = o.after != null;
    for (words) |wd| try placeWidget(it, app, app.find(try it.str(wd)).?, o, &anchor_widget, &after);
    return Value.empty;
}

/// Packs `w` with the options `o`: `pack configure` for one window.
/// `anchor_widget` and `after` give its place in the list, and move to `w`
/// for the next window of the same command.
fn placeWidget(it: *ztcl.Interp, app: *App, w: *Widget, o: Opts, anchor_widget: *?*Widget, after: *bool) ztcl.Error!void {
    const gpa = app.gpa;
    const container = o.in orelse if (anchor_widget.*) |aw| entryOf(aw).?.in else if (entryOf(w)) |e| (if (e.managed and w.manager == &manager) e.in else w.parent.?) else w.parent.?;
    if (it.tcl9()) {
        if (container == w) return it.fail("can't pack \"{s}\" inside itself", .{w.path});
        if (!grid.canHold(container, w)) return it.fail("can't pack \"{s}\" inside \"{s}\"", .{ w.path, container.path });
    }
    if (container == w) return it.fail("can't pack {s} inside itself", .{w.path});
    if (!grid.canHold(container, w)) return it.fail("can't pack {s} inside {s}", .{ w.path, container.path });
    if (layout.wouldLoop(w, container)) return layout.failLoop(it, w, container);
    // The old manager lets go first, so a container that it leaves empty can
    // change its manager. A page of a notebook leaves it after the checks: a
    // failed command keeps the page.
    if (w.manager) |m| if (m != &manager and !m.coexists) m.forget(w);
    const cont = try ensureContainer(container);
    try layout.checkShare(container, &manager, true, cont.propagate);
    if (w.manager) |m| if (m != &manager) m.forget(w);
    const e = entryOf(w) orelse blk: {
        const ne = try gpa.create(Entry);
        ne.* = .{ .in = container };
        w.pack_data = ne;
        break :blk ne;
    };
    // `-after` or `-before` the window itself keeps its place, as the
    // test `prevPtr == contentPtr` of ConfigureContent in tkPack.c.
    // A packed window with no -in, -after, or -before keeps its place too.
    const packed_here = e.managed and w.manager == &manager and e.in == container;
    const keep = packed_here and (anchor_widget.* == w or (o.in == null and o.after == null and o.before == null));
    if (keep) {} else if (e.managed and w.manager == &manager) {
        unlinkManaged(e, w);
    } else {
        // A window that is not packed now starts from the defaults, as in
        // Tk: the options of an earlier `pack` do not come back.
        if (e.managed) unlinkManaged(e, w);
        e.* = .{ .in = container };
    }
    e.old_style = false;
    if (o.side) |v| e.side = v;
    if (o.anchor) |v| e.anchor = v;
    if (o.expand) |v| e.expand = v;
    if (o.fill) |v| e.fill = v;
    if (o.ipadx) |v| e.ipadx = v;
    if (o.ipady) |v| e.ipady = v;
    if (o.padx) |v| e.padx = v;
    if (o.pady) |v| e.pady = v;
    e.in = container;
    var pos: usize = cont.list.items.len;
    if (anchor_widget.*) |aw| {
        for (cont.list.items, 0..) |x, k| if (x == aw) {
            pos = if (after.*) k + 1 else k;
            break;
        };
    }
    if (!keep) try cont.list.insert(gpa, pos, w);
    e.managed = true;
    w.manager = &manager;
    w.forgotten = false;
    w.dirty.layout = true;
    // With -after or -before, the next window of the same command
    // goes after this one. With neither, each window goes at the end
    // of the list of its own parent, as the manual page says.
    if (o.after != null or o.before != null) {
        anchor_widget.* = w;
        after.* = true;
    }
    container.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// The checks of the typed options of a call, and their form for
/// `placeWidget`. A pad below 0 gives the message of the word.
fn lower(it: *ztcl.Interp, o: Options) ztcl.Error!Opts {
    inline for (.{ "padx", "padx_right", "pady", "pady_bottom", "ipadx", "ipady" }) |n| {
        if (@field(o, n)) |v| if (v < 0) {
            const word = comptime if (std.mem.indexOfScalar(u8, n, '_')) |k| n[0..k] else n;
            return it.failCode("TK VALUE PADDING DIST", "bad " ++ word ++ " value \"{d}\": must be positive screen distance", .{v});
        };
    }
    inline for (.{ "before", "after" }) |n| if (@field(o, n)) |w| {
        _ = try packedEntry(it, w);
    };
    return .{
        .after = o.after,
        .before = o.before,
        .in = o.in_,
        .anchor = o.anchor,
        .expand = o.expand,
        .fill = if (o.fill) |f| switch (f) {
            .none => .{},
            .x => .{ .x = true },
            .y => .{ .y = true },
            .both => .{ .x = true, .y = true },
        } else null,
        .ipadx = o.ipadx,
        .ipady = o.ipady,
        .padx = if (o.padx) |a| .{ a, o.padx_right orelse a } else if (o.padx_right) |b| .{ 0, b } else null,
        .pady = if (o.pady) |a| .{ a, o.pady_bottom orelse a } else if (o.pady_bottom) |b| .{ 0, b } else null,
        .side = o.side,
    };
}

/// `pack configure` of one window with typed options: the core of the
/// Tcl command and of the native API (src/api/adapt.zig).
pub fn configure(w: *Widget, o: Options) ztcl.Error!void {
    const it = w.app.it;
    if (w.isToplevel()) return options.failCode(it, "TK GEOMETRY TOPLEVEL", null, "can't pack \"{s}\": it's a top-level window", .{w.path});
    const lo = try lower(it, o);
    var anchor_widget: ?*Widget = lo.after orelse lo.before;
    var after = lo.after != null;
    try placeWidget(it, w.app, w, lo, &anchor_widget, &after);
}

/// True when the container manages a widget of another parent.
fn hasForeign(w: *const Widget) bool {
    for (order(w)) |s| if (s.parent != w) return true;
    return false;
}
