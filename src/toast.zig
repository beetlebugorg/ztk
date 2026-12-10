//! `ztk::toast TEXT ?-duration MS?`: a short message at the bottom of
//! the main window. The message is a label with the style class `toast`,
//! placed at the bottom center of `.`. It slides up from below the edge
//! to 24 pixels above its height in 13 steps of 16 ms, with the ease-out
//! curve 1 - (1 - t)^3, stays for MS, slides back, and goes away. With
//! less motion (`anim.reduced`), each slide is one step.
//!
//! A slide is a native timer of the loop with a heap record. The record
//! keeps the path and the serial of the label, so a label that a script
//! destroys, or a new widget at the same path, ends the slide.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const widget = @import("widget.zig");
const label = @import("widgets/label.zig");
const place = @import("place.zig");
const style = @import("style.zig");
const anim = @import("anim.zig");
const layout = @import("layout.zig");
const Value = ztcl.Value;

const steps = 13;
const step_us = 16_000;
/// The time of a slide: 13 steps of 16 ms, rounded to 220 ms as in the
/// docs.
const slide_ms = 220;

const Slide = struct {
    app: *App,
    path: []u8,
    serial: u64,
    y0: i32,
    y1: i32,
    step: u32,
    remove: bool,
    /// The list of the slides of the app (`App.toast_slides`).
    prev: ?*Slide = null,
    next: ?*Slide = null,
};

/// Frees each slide that waits for a timer, at the end of the app. The
/// timers do not run after that.
pub fn deinit(app: *App) void {
    while (head(app)) |s| freeSlide(s);
}

fn head(app: *App) ?*Slide {
    return @ptrCast(@alignCast(app.toast_slides));
}

pub fn register(it: *ztcl.Interp) !void {
    try it.register("ztk::toast", cmdToast);
}

fn cmdToast(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs("ztk::toast text ?arg ...?");
    const opts = argv[2..];
    var i: usize = 0;
    while (i < opts.len) : (i += 2) {
        const k = try it.str(opts[i]);
        if (!std.mem.eql(u8, k, "-duration")) return it.fail("bad option \"{s}\": must be -duration", .{k});
    }
    if (opts.len % 2 == 1) return it.fail("value for \"{s}\" missing", .{try it.str(opts[opts.len - 1])});
    var ms: i64 = 2500;
    i = 0;
    while (i < opts.len) : (i += 2) ms = try it.int(opts[i + 1]);
    const a = it.alloc();
    app.toasts +%= 1;
    const path = try std.fmt.allocPrint(a, ".__ztk_toast{d}", .{app.toasts});
    const w = try widget.make(app, app.classes.get("label") orelse &label.class, path, &.{ .{ .str = "-text" }, argv[1] });
    _ = try style.cmdClass(it, &.{ .{ .str = "ztk::class" }, .{ .str = path }, .{ .str = "add" }, .{ .str = "toast" } }, null);
    _ = try place.command(it, &.{ .{ .str = "place" }, .{ .str = path }, .{ .str = "-relx" }, .{ .str = "0.5" }, .{ .str = "-rely" }, .{ .str = "1.0" }, .{ .str = "-anchor" }, .{ .str = "n" }, .{ .str = "-y" }, .{ .str = "0" } }, null);
    app.ensureStyle(w);
    layout.measureNow(w);
    const up = -w.req.h - 24;
    try start(app, w, 0, up, 0, false);
    const out = try newSlide(app, w, up, 0, true);
    _ = app.loop.addNative((@max(ms, 0) + slide_ms) * 1000, stepCb, out) catch |e| {
        freeSlide(out);
        return e;
    };
    return .{ .str = path };
}

fn newSlide(app: *App, w: *widget.Widget, y0: i32, y1: i32, remove: bool) !*Slide {
    const s = try app.gpa.create(Slide);
    errdefer app.gpa.destroy(s);
    s.* = .{ .app = app, .path = try app.gpa.dupe(u8, w.path), .serial = w.serial, .y0 = y0, .y1 = y1, .step = 0, .remove = remove, .next = head(app) };
    if (s.next) |n| n.prev = s;
    app.toast_slides = s;
    return s;
}

fn freeSlide(s: *Slide) void {
    if (s.prev) |p| p.next = s.next else s.app.toast_slides = s.next;
    if (s.next) |n| n.prev = s.prev;
    s.app.gpa.free(s.path);
    s.app.gpa.destroy(s);
}

/// Runs the first step of a slide now; the next steps run on timers.
fn start(app: *App, w: *widget.Widget, y0: i32, y1: i32, step: u32, remove: bool) !void {
    const s = try newSlide(app, w, y0, y1, remove);
    s.step = step;
    stepCb(s);
}

fn stepCb(ctx: ?*anyopaque) void {
    const s: *Slide = @ptrCast(@alignCast(ctx.?));
    const app = s.app;
    if (app.closing) return;
    const w = app.find(s.path) orelse return freeSlide(s);
    if (w.serial != s.serial) return freeSlide(s);
    if (anim.reduced(app)) s.step = steps;
    const t = @min(1.0, @as(f64, @floatFromInt(s.step)) / steps);
    const e = 1 - std.math.pow(f64, 1 - t, 3);
    const y = @as(i32, @intFromFloat(@round(@as(f64, @floatFromInt(s.y0)) + @as(f64, @floatFromInt(s.y1 - s.y0)) * e)));
    var buf: [16]u8 = undefined;
    const ys = std.fmt.bufPrint(&buf, "{d}", .{y}) catch unreachable;
    _ = place.command(app.it, &.{ .{ .str = "place" }, .{ .str = "configure" }, .{ .str = s.path }, .{ .str = "-y" }, .{ .str = ys } }, null) catch {};
    if (s.step < steps) {
        s.step += 1;
        _ = app.loop.addNative(step_us, stepCb, s) catch return freeSlide(s);
        return;
    }
    if (s.remove) widget.destroy(w);
    freeSlide(s);
}
