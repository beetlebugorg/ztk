//! The animations of canvas items (`canvas.zig`): `ztk::animate {.c tagOrId}`
//! with `-coords` and the color options. Each frame of the UI thread moves
//! the tracks of each item with its easing; the paint gives the render thread
//! the quads at the time of the frame and at the end, so the render thread
//! moves them while the UI thread is busy.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const anim = @import("../anim.zig");
const easing = @import("../base/easing.zig");
const items = @import("items.zig");
const along = @import("along.zig");
const App = @import("../app.zig").App;
const Widget = widget.Widget;
const Value = ztcl.Value;
const ItemT = @import("canvas.zig").ItemT;
const Painter = @import("painter.zig").Painter;
const Quad = @import("../scene.zig").Quad;
const Kind = @import("../scene.zig").Kind;
const changed = @import("canvas.zig").changed;
const dataOf = @import("canvas.zig").dataOf;
const deinit = @import("canvas.zig").deinit;
const findOpt = @import("create.zig").findOpt;
const itemOptText = @import("create.zig").itemOptText;
const item_color = @import("canvas.zig").item_color;
const matching = @import("search.zig").matching;
const readCoords = @import("create.zig").readCoords;
const reparse = @import("create.zig").reparse;
const ownVals = @import("create.zig").ownVals;
const touch = @import("extent.zig").touch;

// ---- Item animations ----

const Track = struct {
    /// The option index, or null for the coordinates.
    opt: ?usize,
    color: bool,
    from: []f64,
    to: []f64,
};

pub const ItemAnim = struct {
    id: u32,
    canvas: *Widget,
    item: u32,
    tracks: []Track,
    start_us: i64,
    duration_ms: u32,
    delay_ms: u32,
    timing: easing.Timing,
    repeat: u32,
    paused_at: ?i64 = null,
    command: []u8 = &.{},

    pub fn deinit(a: *ItemAnim, gpa: std.mem.Allocator) void {
        for (a.tracks) |t| {
            gpa.free(t.from);
            gpa.free(t.to);
        }
        gpa.free(a.tracks);
        gpa.free(a.command);
    }

    pub fn lenUs(a: *const ItemAnim) i64 {
        const d: i64 = switch (a.timing) {
            .spring => |p| @intFromFloat(easing.springDuration(p) * 1_000_000),
            else => @as(i64, a.duration_ms) * 1000,
        };
        return @max(d, 1);
    }

    /// The eased progress at a time, and whether the animation ended.
    pub fn progress(a: *const ItemAnim, app: *App, now_us: i64) struct { p: f32, done: bool, started: bool } {
        if (anim.reduced(app)) return .{ .p = 1, .done = true, .started = true };
        const since = now_us - a.start_us - @as(i64, a.delay_ms) * 1000;
        if (since < 0) return .{ .p = 0, .done = false, .started = false };
        const len = a.lenUs();
        const runs = @divFloor(since, len);
        if (a.repeat != 0 and runs >= a.repeat) return .{ .p = 1, .done = true, .started = true };
        return .{ .p = a.timing.eval(@as(f32, @floatFromInt(since - runs * len)) / @as(f32, @floatFromInt(len))), .done = false, .started = true };
    }
};

pub fn findItemAnim(app: *App, w: *Widget, id: u32) ?*ItemAnim {
    for (app.opt_anims.items.items) |*a| if (a.canvas == w and a.item == id and a.paused_at == null) return a;
    return null;
}

pub fn dropAnims(app: *App, w: *Widget) void {
    var i: usize = 0;
    const l = &app.opt_anims.items;
    while (i < l.items.len) {
        if (l.items[i].canvas == w) {
            l.items[i].deinit(app.gpa);
            _ = l.orderedRemove(i);
        } else i += 1;
    }
}

fn colorVals(c: geom.Color) [4]f64 {
    return .{ @floatFromInt(c.r), @floatFromInt(c.g), @floatFromInt(c.b), @floatFromInt(c.a) };
}

fn byte(v: f64) u8 {
    return @intFromFloat(std.math.clamp(@round(v), 0, 255));
}

/// Writes the values of the tracks at a progress into the item. Returns
/// true when a value changed, so the same time gives no new frame.
fn applyTracks(w: *Widget, item: *ItemT, tracks: []const Track, p: f32) bool {
    const gpa = w.app.gpa;
    var moved = false;
    for (tracks) |tr| {
        if (tr.opt == null) {
            if (item.coords().len != tr.to.len) continue;
            for (item.coords(), tr.from, tr.to) |*c, f, t| {
                const v = f + (t - f) * p;
                if (c.* != v) moved = true;
                c.* = v;
            }
            continue;
        }
        const k = tr.opt.?;
        var buf: [64]u8 = undefined;
        const text = if (tr.color) blk: {
            var v: [4]f64 = undefined;
            for (&v, tr.from, tr.to) |*x, f, t| x.* = f + (t - f) * p;
            const col: geom.Color = .{ .r = byte(v[0]), .g = byte(v[1]), .b = byte(v[2]), .a = byte(v[3]) };
            var cb: [9]u8 = undefined;
            break :blk std.fmt.bufPrint(&buf, "{s}", .{col.formatTkAlpha(&cb)}) catch continue;
        } else blk: {
            var v = tr.from[0] + (tr.to[0] - tr.from[0]) * p;
            // A curve that passes its end, or a spring, can go below 0 on
            // the way to 0. No width is below 0 (ztk#2585).
            switch (items.optsOf(item.type)[k].field) {
                .width, .active_width, .disabled_width, .text_width, .win_width, .win_height => v = @max(v, 0),
                else => {},
            }
            break :blk std.fmt.bufPrint(&buf, "{d}", .{v}) catch continue;
        };
        if (item.style.vals[k]) |s| if (std.mem.eql(u8, s, text)) continue;
        const copy = gpa.dupe(u8, text) catch continue;
        const vals = ownVals(w, item) catch {
            gpa.free(copy);
            continue;
        };
        if (vals[k]) |s| gpa.free(s);
        vals[k] = copy;
        moved = true;
    }
    if (moved) reparse(w, item);
    return moved;
}

/// Moves each item animation to a time. Returns true when one still runs.
pub fn tickAnims(app: *App, now_us: i64) bool {
    var running = false;
    var i: usize = 0;
    const l = &app.opt_anims.items;
    while (i < l.items.len) {
        const a = &l.items[i];
        const w = a.canvas;
        const item = if (w.alive()) dataOf(w).store.get(a.item) else null;
        if (item == null) {
            a.deinit(app.gpa);
            _ = l.orderedRemove(i);
            continue;
        }
        if (a.paused_at != null) {
            i += 1;
            continue;
        }
        const pr = a.progress(app, now_us);
        if (pr.started or pr.done) {
            if (applyTracks(w, item.?, a.tracks, pr.p)) touch(w, item.?);
        }
        if (pr.done) {
            if (a.command.len > 0) _ = app.loop.addIdle(a.command) catch {};
            a.deinit(app.gpa);
            _ = l.orderedRemove(i);
            continue;
        }
        running = true;
        i += 1;
    }
    return running;
}

/// True when an animation changes the place of a text along a path. The
/// quads of the text then follow the path and not the straight line
/// between two paints, so the text and its base item paint at each tick
/// of the animation clock. An animation of colors alone changes no place.
fn bendsAlong(w: *Widget, item: *const ItemT) bool {
    const st = &dataOf(w).along;
    if (!st.any()) return false;
    if (along.on(item)) {
        if (places(w, item.id)) return true;
        const c = item.ex().along orelse return false;
        return places(w, (c.group.base orelse return false).id);
    }
    return st.bases.contains(@constCast(item)) and places(w, item.id);
}

/// True when a running animation of the item changes more than colors.
fn places(w: *Widget, id: u32) bool {
    for (w.app.opt_anims.items.items) |*a| {
        if (a.canvas != w or a.item != id or a.paused_at != null) continue;
        for (a.tracks) |tr| if (!tr.color) return true;
    }
    return false;
}

/// True when the render thread can make each paint between two paints of an
/// item. It mixes the rect and the colors of a quad. The triangles of a mesh
/// are not in the quad, so a mesh with other points has no paint between: the
/// render thread would cut the triangles of the end with a rect on its way.
fn canMix(from: []const Quad, to: []const Quad) bool {
    for (from, to) |a, b| {
        if (a.kind != b.kind) return false;
        // `uv[0]` of a mesh is the hash of its points.
        if (a.kind == @backingInt(Kind.mesh) and @as(u32, @bitCast(a.uv[0])) != @as(u32, @bitCast(b.uv[0]))) return false;
    }
    return true;
}

/// The progress of the second paint of an item: its end. A move that passes
/// its end, as a spring does, comes close to it on its way, and two paints
/// that are close to each other say little about a place far from both. Such a
/// move takes its start in its second half.
fn otherEnd(timing: easing.Timing, p: f32) f32 {
    return if (p > 0.5 and timing.passesEnd()) 0 else 1;
}

/// Paints an item now and at the end of its animation, and gives the
/// render thread both sets. Returns false, with no quad added, when the
/// item paints in the usual way at each tick of the clock. An item whose
/// two paints do not mix paints here as it is now, with no work for the
/// render thread.
pub fn paintAnimated(p: *Painter, item: *ItemT, a: *ItemAnim, now_us: i64) !bool {
    const app = p.w.app;
    const fr = app.anim_frame orelse return false;
    if (bendsAlong(p.w, item)) return false;
    const pr = a.progress(app, now_us);
    if (pr.done or !pr.started or @abs(1 - pr.p) < 1e-3) return false;
    const quads = &p.b.scene.quads;
    const at = quads.items.len;
    // Both paints keep the quads outside the clip, so quad k is the same
    // glyph in each. With the culling, a text that the edge of the canvas
    // cuts kept other glyphs in each paint with the same count, and the
    // render thread drew the glyphs of the end at the places of now
    // (ztk#2586), as `paintStops` of app.zig says for a widget.
    const cull = p.b.cull;
    p.b.cull = false;
    defer p.b.cull = cull;
    try p.item(item);
    const n = quads.items.len - at;
    if (n == 0) return true;
    // The other paint: the item with the values of that end, then its own values again.
    const other = otherEnd(a.timing, pr.p);
    const gpa = app.gpa;
    const saved_coords = try gpa.dupe(f64, item.coords());
    defer gpa.free(saved_coords);
    // The style of now stays with one more count, and comes back after.
    const styles = &dataOf(p.w).styles;
    const saved_style = item.style;
    saved_style.refs += 1;
    var restored = false;
    defer if (!restored) styles.release(gpa, saved_style);
    _ = applyTracks(p.w, item, a.tracks, other);
    @import("extent.zig").markStale(p.w, item);
    try p.item(item);
    // Put the values of now back.
    @memcpy(item.coords(), saved_coords);
    styles.release(gpa, item.style);
    item.style = saved_style;
    restored = true;
    reparse(p.w, item);
    const m = quads.items.len - at - n;
    // The item stays as it is now, and each tick of the clock paints it again.
    if (m != n or !canMix(quads.items[at..][0..n], quads.items[at + n ..][0..n])) {
        quads.shrinkRetainingCapacity(at + n);
        return true;
    }
    const mark = fr.anim_quads.items.len;
    // The sets go in the order of their progress.
    const here = quads.items[at..][0..n];
    const there = quads.items[at + n ..][0..n];
    try fr.anim_quads.ensureUnusedCapacity(p.b.gpa, 2 * n);
    fr.anim_quads.appendSliceAssumeCapacity(if (other == 0) there else here);
    fr.anim_quads.appendSliceAssumeCapacity(if (other == 0) here else there);
    quads.shrinkRetainingCapacity(at + n);
    const off_at = fr.anim_offsets.items.len;
    try fr.anim_offsets.appendSlice(p.b.gpa, if (other == 0) &.{ 0, pr.p } else &.{ pr.p, 1 });
    try fr.anims.append(p.b.gpa, .{
        .first = @intCast(at),
        .count = @intCast(n),
        .from = @intCast(mark),
        .stops = 2,
        .offsets = @intCast(off_at),
        .start_us = a.start_us,
        .delay_us = @as(i64, a.delay_ms) * 1000,
        .len_us = a.lenUs(),
        .timing = a.timing,
        .iterations = @floatFromInt(a.repeat),
    });
    return true;
}

/// `ztk::animate {.c tagOrId} ?-option value ...?`: one animation for
/// each item that matches. `-coords` needs a list of the same length as
/// the coordinates of the item. Returns the id of the last animation.
pub fn animateItems(w: *Widget, it: *ztcl.Interp, target: Value, args: []const Value, timing: easing.Timing, duration_ms: u32, delay_ms: u32, repeat: u32, command: []const u8) ztcl.Error!Value {
    const app = w.app;
    const gpa = app.gpa;
    const list = try matching(w, it, target);
    if (list.len == 0) return it.fail("no item matches \"{s}\"", .{try it.str(target)});
    var last: u32 = 0;
    const now = app.platform.nowUs();
    for (list) |item| {
        var tracks: std.ArrayListUnmanaged(Track) = .empty;
        errdefer {
            for (tracks.items) |t| {
                gpa.free(t.from);
                gpa.free(t.to);
            }
            tracks.deinit(gpa);
        }
        var k: usize = 0;
        while (k + 1 < args.len) : (k += 2) {
            const name = try it.str(args[k]);
            if (std.mem.eql(u8, name, "-coords")) {
                var cs: std.ArrayListUnmanaged(f64) = .empty;
                try readCoords(w, it, &.{args[k + 1]}, &cs);
                if (cs.items.len != item.coords().len) return it.fail("-coords needs {d} numbers for item {d}", .{ item.coords().len, item.id });
                try tracks.append(gpa, .{ .opt = null, .color = false, .from = try gpa.dupe(f64, item.coords()), .to = try gpa.dupe(f64, cs.items) });
                continue;
            }
            const opts = items.optsOf(item.type);
            const i = try findOpt(it, opts, name);
            const text = try it.str(args[k + 1]);
            const f = opts[i].field;
            const is_color = switch (f) {
                .fill, .active_fill, .disabled_fill, .outline, .active_outline, .disabled_outline, .foreground, .background => true,
                else => false,
            };
            if (is_color) {
                const to = geom.Color.parseTkAlpha(text) orelse return it.fail("can't animate {s} to \"{s}\"", .{ opts[i].name, text });
                var cur = geom.Color.parseTkAlpha(try itemOptText(item, it, i)) orelse to;
                if (item.style.vals[i] == null and std.mem.eql(u8, opts[i].default, item_color)) {
                    app.ensureStyle(w);
                    cur = w.style.color;
                }
                if ((try itemOptText(item, it, i)).len == 0) cur = .{ .r = to.r, .g = to.g, .b = to.b, .a = 0 };
                try tracks.append(gpa, .{ .opt = i, .color = true, .from = try gpa.dupe(f64, &colorVals(cur)), .to = try gpa.dupe(f64, &colorVals(to)) });
            } else {
                const to = items.parseDist(text, app.scaling) orelse return it.fail("can't animate {s} to \"{s}\"", .{ opts[i].name, text });
                const cur = items.parseDist(try itemOptText(item, it, i), app.scaling) orelse 0;
                try tracks.append(gpa, .{ .opt = i, .color = false, .from = try gpa.dupe(f64, &.{cur}), .to = try gpa.dupe(f64, &.{to}) });
            }
        }
        if (tracks.items.len == 0) return it.fail("no option to animate", .{});
        // A new animation of an option of the item removes it from the old one.
        var i: usize = 0;
        const l = &app.opt_anims.items;
        while (i < l.items.len) {
            const o = &l.items[i];
            if (o.canvas == w and o.item == item.id) {
                var keep: usize = 0;
                for (o.tracks) |tr| {
                    var hit = false;
                    for (tracks.items) |t| if (std.meta.eql(t.opt, tr.opt)) {
                        hit = true;
                    };
                    if (hit) {
                        gpa.free(tr.from);
                        gpa.free(tr.to);
                    } else {
                        o.tracks[keep] = tr;
                        keep += 1;
                    }
                }
                o.tracks = gpa.realloc(o.tracks, keep) catch o.tracks[0..keep];
                if (keep == 0) {
                    o.deinit(gpa);
                    _ = l.orderedRemove(i);
                    continue;
                }
            }
            i += 1;
        }
        const id = app.opt_anims.next_id;
        app.opt_anims.next_id += 1;
        var a: ItemAnim = .{ .id = id, .canvas = w, .item = item.id, .tracks = &.{}, .start_us = now, .duration_ms = duration_ms, .delay_ms = delay_ms, .timing = timing, .repeat = repeat };
        a.command = try gpa.dupe(u8, command);
        a.tracks = try tracks.toOwnedSlice(gpa);
        l.append(gpa, a) catch |e| {
            a.deinit(gpa);
            return e;
        };
        last = id;
    }
    changed(w);
    app.requestFrame();
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "anim#{d}", .{last}) };
}
