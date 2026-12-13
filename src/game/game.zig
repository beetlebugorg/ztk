//! `ztk::game`: the loop, the actions, the random numbers, the fit of
//! the view, and the saves of a 2D game (docs/dev/game-apis.md, stage 1).
//!
//! The loop. Each frame of the view (the toplevel `.`, or the toplevel
//! of `game view`) adds the time since the last frame to an
//! accumulator, in units of microseconds times the rate, so a step is
//! exactly 1,000,000 units and the sum has no rounding. Each whole step
//! runs the `-update` script with the step in seconds. When a frame comes
//! late, at most `-maxsteps` steps run, and the rest are dropped and
//! counted. Then the `-draw` script runs once with the fraction of a step
//! that is left (0 to 1). The steps run before the paint of the frame,
//! so the frame shows them.
//!
//! `-scale` gives the seconds of the game in each second of the clock,
//! in thousandths: the accumulator gets the gap times the rate times
//! the scale, and the part below one unit stays in `acc_milli`, so a
//! scale has no drift. The step of the update script stays 1/rate: the
//! scale changes how many steps run in a second, and a game gives the
//! same result for the same input at each scale. Scale 0 runs no step
//! and keeps the draw script. `game time` counts the steps; it goes on
//! over `game stop` and a new `game loop`, and `-time` sets it.
//!
//! The time comes from the frame events of the backend. After a frame,
//! the loop asks for the next frame when the clock moved since the last
//! request. When the clock did not move (the headless backend, whose
//! clock moves only in a wait), a native timer of the loop wakes the
//! backend at the start of the next step. So a headless run gives
//! exactly one step for each 1/rate seconds of its clock, and
//! `ztk::clock set` moves the clock by hand for a test of a late frame.
//!
//! A step over its `-budget` of compute units, or an error of a script,
//! stops the loop and goes to `bgerror`. The background of the app
//! (`lifecycle`), and with `-pauseonblur 1` a focus loss of the view,
//! pause the loop and send `<<GamePause>>` to the view. The return sends
//! `<<GameResume>>`, and the loop stays paused until `game resume`.
//!
//! `game random` is splitmix64 (Steele, Lea, and Flood, 2014): integer
//! operations only, so each platform gives the same numbers for a seed.
//! The default seed is 0. A float is the top 53 bits times 2^-53, and an
//! integer range uses rejection, so each value has the same chance.
//!
//! Each string of a script is data here: a name of an action or a save
//! is a key of a table, and the text of a save is read as a list. No
//! string of a save goes to `eval`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const app_mod = @import("../app.zig");
const App = app_mod.App;
const bind = @import("../bind.zig");
const dispatch = @import("../dispatch.zig");
const event = @import("../base/event.zig");
const Widget = @import("../widget.zig").Widget;
const input = @import("input.zig");
const store = @import("store.zig");
const Value = ztcl.Value;

/// A step is this many units of the accumulator.
const unit: u64 = 1_000_000;
/// The longest gap between two frames that the accumulator counts: 10 s.
const max_gap_us: u64 = 10_000_000;
const max_steps_of_call = 100_000;

const library = @embedFile("../library/game.tcl");

pub const Game = struct {
    update: []u8 = &.{},
    draw: []u8 = &.{},
    /// `-update` and `-draw` when each is a command value of ztcl
    /// (ztcl#2395), held: its text alone does not name the command
    /// (ztk#2247).
    update_held: ?Value = null,
    draw_held: ?Value = null,
    rate: u32 = 60,
    maxsteps: u32 = 5,
    budget: u64 = 0,
    pause_on_blur: bool = false,
    running: bool = false,
    paused: bool = false,
    /// The app or the window paused the loop. The script did not.
    auto: bool = false,
    in_step: bool = false,
    last_us: i64 = 0,
    acc: u64 = 0,
    /// The part of the accumulator below one unit, in thousandths.
    acc_milli: u64 = 0,
    /// The seconds of the game in each second of the clock, in thousandths.
    scale_milli: u64 = 1000,
    time: u64 = 0,
    dropped: u64 = 0,
    frames: u64 = 0,
    requested_us: i64 = -1,
    wake: ?u64 = null,
    rng: u64 = 0,
    seed: i64 = 0,
    /// The view: a toplevel, its origin inside the padding of the fit,
    /// and its logical size (0: the size of the toplevel).
    view: []u8 = &.{},
    origin_x: i32 = 0,
    origin_y: i32 = 0,
    size_w: i32 = 0,
    size_h: i32 = 0,
    lib_loaded: bool = false,
    input: input.Input = .{},
    saves: store.Store = .{},
};

const hooks: app_mod.GameHooks = .{ .frame = onFrame, .focus = onFocus, .lifecycle = onLifecycle, .see = onEvent, .deinit = deinit };

fn get(app: *App) ?*Game {
    return @ptrCast(@alignCast(app.game_ctx orelse return null));
}

fn ensure(app: *App) !*Game {
    if (get(app)) |g| return g;
    const g = try app.gpa.create(Game);
    g.* = .{};
    app.game_ctx = g;
    app.game = &hooks;
    return g;
}

fn deinit(app: *App) void {
    const g = get(app) orelse return;
    const gpa = app.gpa;
    gpa.free(g.update);
    gpa.free(g.draw);
    if (g.update_held) |v| app.it.release(v);
    if (g.draw_held) |v| app.it.release(v);
    gpa.free(g.view);
    g.input.deinit(gpa);
    g.saves.deinit(gpa);
    gpa.destroy(g);
    app.game_ctx = null;
    app.game = null;
}

fn viewTop(app: *App, g: *Game) ?*Widget {
    return app.find(if (g.view.len > 0) g.view else ".");
}

// ---- The loop ----

fn onFrame(app: *App, top: *Widget, _: i64) void {
    const g = get(app) orelse return;
    if (!g.running or g.in_step) return;
    if (viewTop(app, g) != top) return;
    // The clock of the frame, as `App.frame` reads it for the animations.
    const now = app.platform.nowUs();
    if (g.paused) {
        g.last_us = now;
        return;
    }
    const moved = now != g.last_us;
    if (now > g.last_us) {
        const gap: u64 = @min(@as(u64, @intCast(now - g.last_us)), max_gap_us);
        g.acc_milli += gap * g.rate * g.scale_milli;
        g.acc += g.acc_milli / 1000;
        g.acc_milli %= 1000;
    }
    g.last_us = now;
    var n = g.acc / unit;
    g.acc %= unit;
    if (n > g.maxsteps) {
        g.dropped += n - g.maxsteps;
        n = g.maxsteps;
    }
    var ran = false;
    var i: u64 = 0;
    while (i < n and g.running and !g.paused) : (i += 1) {
        if (!step(app, g)) return;
        ran = true;
    }
    if (moved and g.running) {
        if (!drawCall(app, g)) return;
        ran = ran or g.draw.len > 0;
    }
    if (ran and top.alive()) top.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    schedule(app, g, now);
}

/// The least time between two frames of the loop: 4 ms, faster than the
/// refresh of a display of 240 Hz.
const min_frame_us: i64 = 4000;

/// Asks for the next frame, or wakes the backend at the next step when
/// its clock did not move since the last request.
fn schedule(app: *App, g: *Game, now: i64) void {
    if (!g.running or g.paused) return;
    if (g.wake) |id| {
        _ = app.loop.cancel(id);
        g.wake = null;
    }
    // A display gives the next frame at its next refresh. A backend with
    // no refresh, such as the headless one on the real clock, gives it at
    // once: so a frame comes at most each `min_frame_us`, and `update`
    // ends while the loop runs.
    const since = now - g.requested_us;
    if (now != g.requested_us and (g.requested_us < 0 or since >= min_frame_us)) {
        g.requested_us = now;
        app.requestFrame();
        return;
    }
    const soon: ?i64 = if (now != g.requested_us) min_frame_us - since else null;
    // Scale 0 runs no step: the next frame comes from the next change.
    if (g.scale_milli == 0 and soon == null) return;
    var us: i64 = soon orelse std.math.maxInt(i64);
    if (g.scale_milli != 0) {
        const left = unit - g.acc;
        const per = g.rate * g.scale_milli;
        us = @min(us, @as(i64, @intCast((left * 1000 + per - 1) / per)));
    }
    g.wake = app.loop.addNative(us, wakeUp, app) catch null;
}

fn wakeUp(ctx: ?*anyopaque) void {
    const app: *App = @ptrCast(@alignCast(ctx.?));
    const g = get(app) orelse return;
    g.wake = null;
    if (g.running and !g.paused) app.requestFrame();
}

fn stopLoop(app: *App, g: *Game) void {
    g.running = false;
    if (g.wake) |id| {
        _ = app.loop.cancel(id);
        g.wake = null;
    }
}

/// One update step. False when the step failed and stopped the loop.
fn step(app: *App, g: *Game) bool {
    g.input.latch();
    g.time += 1;
    if (g.update.len == 0) return true;
    const it = app.it;
    const dt = it.str(.{ .double = 1.0 / @as(f64, @floatFromInt(g.rate)) }) catch return true;
    const text = std.fmt.allocPrint(app.gpa, "{s} {s}", .{ g.update, dt }) catch return true;
    defer app.gpa.free(text);
    return run(app, g, text, g.update_held, dt, g.budget);
}

fn drawCall(app: *App, g: *Game) bool {
    g.frames += 1;
    if (g.draw.len == 0) return true;
    const it = app.it;
    const f: f64 = @as(f64, @floatFromInt(g.acc)) / @as(f64, @floatFromInt(unit));
    const alpha = it.str(.{ .double = f }) catch return true;
    const text = std.fmt.allocPrint(app.gpa, "{s} {s}", .{ g.draw, alpha }) catch return true;
    defer app.gpa.free(text);
    return run(app, g, text, g.draw_held, alpha, 0);
}

fn runHeld(it: *ztcl.Interp, hv: Value, arg: []const u8) ztcl.Error!Value {
    const l = try ztcl.value.newList(it.alloc(), &.{ hv, .{ .str = arg } });
    return it.evalScript(try it.heldScript(l));
}

/// Holds `v` in `slot` when it is a command value, and releases the
/// value before it.
fn swapHeld(it: *ztcl.Interp, slot: *?Value, v: Value) !void {
    const held: ?Value = if (it.holdsCommandValue(v)) v else null;
    if (held) |x| try it.hold(x);
    if (slot.*) |x| it.release(x);
    slot.* = held;
}

/// Runs a script of the loop at the global level, as an event handler.
/// An error stops the loop and goes to `bgerror`. A held command value
/// runs as the list of the value and `arg`, with no parse.
fn run(app: *App, g: *Game, text: []const u8, held: ?Value, arg: []const u8, budget: u64) bool {
    const it = app.it;
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    const saved_result = it.result;
    it.frame = &it.global;
    it.ns = "";
    app.enter();
    g.in_step = true;
    defer {
        g.in_step = false;
        it.frame = saved_frame;
        it.ns = saved_ns;
        it.result = saved_result;
        app.leave();
    }
    const old = it.compute_limit;
    const limit = if (budget > 0) @min(old, budget) else old;
    it.compute_limit = limit;
    const r = if (held) |hv| runHeld(it, hv, arg) else it.eval(text);
    const used = limit - it.compute_limit;
    it.compute_limit = old -| used;
    if (r) |_| return true else |e| {
        // `game loop stop` from the script is no failure.
        if (budget > 0 and budget < old and used >= budget) {
            stopLoop(app, g);
            const err = it.failWords(&.{ "ZTK", "GAME", "BUDGET" }, "the update step used its budget of {d} compute units", .{budget});
            app.backgroundError(err);
            return false;
        }
        stopLoop(app, g);
        app.backgroundError(e);
        return false;
    }
}

fn autoPause(app: *App, g: *Game) void {
    g.input.releaseKeys();
    g.input.releasePointers();
    if (!g.running or g.paused) return;
    g.paused = true;
    g.auto = true;
    if (viewTop(app, g)) |v| app.virtualEvent(v, "GamePause");
}

fn autoReturn(app: *App, g: *Game) void {
    if (!g.auto) return;
    g.auto = false;
    if (viewTop(app, g)) |v| app.virtualEvent(v, "GameResume");
}

fn onFocus(app: *App, top: *Widget, focused: bool) void {
    const g = get(app) orelse return;
    if (viewTop(app, g) != top) return;
    if (focused) {
        if (g.pause_on_blur) autoReturn(app, g);
        return;
    }
    if (g.pause_on_blur) autoPause(app, g) else g.input.releaseKeys();
}

fn onLifecycle(app: *App, state: event.Lifecycle) void {
    const g = get(app) orelse return;
    switch (state) {
        .background => autoPause(app, g),
        .foreground => autoReturn(app, g),
        else => {},
    }
}

// ---- Input ----

fn onEvent(app: *App, ev: *const bind.WidgetEvent) void {
    const g = get(app) orelse return;
    const view = viewTop(app, g) orelse return;
    if (!ev.widget.alive() or ev.widget.toplevel() != view) return;
    const o = dispatch.rootOrigin(ev.widget);
    const x: f64 = @floatFromInt(o.x +| ev.x -| g.origin_x);
    const y: f64 = @floatFromInt(o.y +| ev.y -| g.origin_y);
    const w: f64 = @floatFromInt(if (g.size_w > 0) g.size_w else view.geom.w -| 2 * g.origin_x);
    const h: f64 = @floatFromInt(if (g.size_h > 0) g.size_h else view.geom.h -| 2 * g.origin_y);
    // On a touch screen the first finger also gives the button events:
    // the fingers count, and the button events do not. A browser gives
    // the first finger only as the buttons, so they count there.
    const mouse = !app.platform.touch or !app.platform.finger_events;
    switch (ev.type) {
        .key_press => g.input.key(ev.keysym, true),
        .key_release => g.input.key(ev.keysym, false),
        .button_press => if (mouse and ev.button == 1) g.input.down(0, x, y, w, h),
        .button_release => if (mouse and ev.button == 1) g.input.up(0, x, y, w, h),
        .motion => if (mouse) g.input.move(0, x, y, w, h),
        .virtual => {
            const id = (std.fmt.parseInt(u32, ev.data, 10) catch return) +| 1;
            if (std.mem.eql(u8, ev.virtual, "TouchBegan")) {
                g.input.down(id, x, y, w, h);
            } else if (std.mem.eql(u8, ev.virtual, "TouchMoved")) {
                g.input.move(id, x, y, w, h);
            } else if (std.mem.eql(u8, ev.virtual, "TouchEnded")) {
                g.input.up(id, x, y, w, h);
            }
        },
        else => {},
    }
}

// ---- The command ----

const subs = "action, axis, held, info, load, loop, pad, pause, pointers, pressed, random, released, resume, save, step, stop, time, or view";

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

pub fn cmdGame(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs("ztk::game subcommand ?arg ...?");
    const sub = try it.str(argv[1]);
    const g = ensure(app) catch return error.OutOfMemory;
    const args = argv[2..];
    if (eq(sub, "loop")) return cmdLoop(app, g, it, args);
    if (eq(sub, "stop")) {
        if (args.len != 0) return it.wrongArgs("ztk::game stop");
        stopLoop(app, g);
        return Value.empty;
    }
    if (eq(sub, "pause")) {
        if (args.len != 0) return it.wrongArgs("ztk::game pause");
        g.paused = true;
        g.auto = false;
        if (g.wake) |id| {
            _ = app.loop.cancel(id);
            g.wake = null;
        }
        return Value.empty;
    }
    if (eq(sub, "resume")) {
        if (args.len != 0) return it.wrongArgs("ztk::game resume");
        if (g.paused) {
            g.paused = false;
            g.auto = false;
            g.last_us = app.platform.nowUs();
            g.requested_us = -1;
            schedule(app, g, g.last_us);
        }
        return Value.empty;
    }
    if (eq(sub, "step")) {
        if (args.len > 1) return it.wrongArgs("ztk::game step ?count?");
        const n = if (args.len == 1) try it.int(args[0]) else 1;
        if (n < 0 or n > max_steps_of_call) return it.failWords(&.{ "ZTK", "GAME", "STEP" }, "expected a count from 0 to {d} but got \"{d}\"", .{ max_steps_of_call, n });
        if (g.in_step) return it.failWords(&.{ "ZTK", "GAME", "STEP" }, "game step cannot run inside a step of the loop", .{});
        var i: i64 = 0;
        while (i < n) : (i += 1) if (!step(app, g)) break;
        if (n > 0) {
            _ = drawCall(app, g);
            if (viewTop(app, g)) |v| v.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        }
        return Value.empty;
    }
    if (eq(sub, "time")) {
        if (args.len != 0) return it.wrongArgs("ztk::game time");
        return .{ .int = @intCast(g.time) };
    }
    if (eq(sub, "info")) {
        if (args.len != 0) return it.wrongArgs("ztk::game info");
        return info(app, it, g);
    }
    if (eq(sub, "random")) return cmdRandom(g, it, args);
    if (eq(sub, "action")) return cmdAction(app, g, it, args);
    if (eq(sub, "axis")) return cmdAxis(app, g, it, args);
    if (eq(sub, "pressed") or eq(sub, "held") or eq(sub, "released")) {
        if (args.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::game {s} name\"", .{sub});
        const name = try it.str(args[0]);
        const a = g.input.findAction(name) orelse return it.failWords(&.{ "ZTK", "GAME", "ACTION", name }, "no action \"{s}\"", .{name});
        const on = if (eq(sub, "pressed")) a.pressed else if (eq(sub, "held")) a.held else a.released;
        return .{ .int = @intFromBool(on) };
    }
    if (eq(sub, "pointers")) {
        if (args.len != 0) return it.wrongArgs("ztk::game pointers");
        return pointers(it, g);
    }
    if (eq(sub, "pad")) {
        if (args.len != 1 or !eq(try it.str(args[0]), "list")) return it.wrongArgs("ztk::game pad list");
        return Value.empty;
    }
    if (eq(sub, "view")) {
        if (!g.lib_loaded) {
            _ = try it.eval(library);
            g.lib_loaded = true;
        }
        const words = try it.alloc().alloc(Value, args.len + 1);
        words[0] = .{ .str = "::ztk::priv::game::view" };
        @memcpy(words[1..], args);
        return it.callWords(words);
    }
    if (eq(sub, "save")) return cmdSave(app, g, it, args);
    if (eq(sub, "load")) return cmdLoad(app, g, it, args);
    return it.failWords(&.{ "TCL", "LOOKUP", "SUBCOMMAND", sub }, "unknown or ambiguous subcommand \"{s}\": must be " ++ subs, .{sub});
}

fn parseBool(it: *ztcl.Interp, v: Value) ztcl.Error!bool {
    const s = try it.str(v);
    return @import("../options.zig").parseBool(s) orelse it.failWords(&.{ "TCL", "VALUE", "NUMBER" }, "expected boolean value but got \"{s}\"", .{s});
}

fn cmdLoop(app: *App, g: *Game, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len == 0) {
        const a = it.alloc();
        return ztcl.value.newList(a, &.{
            .{ .str = "-update" },      .{ .str = try a.dupe(u8, g.update) },
            .{ .str = "-draw" },        .{ .str = try a.dupe(u8, g.draw) },
            .{ .str = "-rate" },        .{ .int = g.rate },
            .{ .str = "-budget" },      .{ .int = @intCast(g.budget) },
            .{ .str = "-maxsteps" },    .{ .int = g.maxsteps },
            .{ .str = "-pauseonblur" }, .{ .int = @intFromBool(g.pause_on_blur) },
            .{ .str = "-scale" },       .{ .double = @as(f64, @floatFromInt(g.scale_milli)) / 1000 },
        });
    }
    if (args.len % 2 != 0) return it.wrongArgs("ztk::game loop ?-option value ...?");
    if (g.in_step) return it.failWords(&.{ "ZTK", "GAME", "LOOP" }, "game loop cannot change the loop inside a step", .{});
    // Check each value before the first change.
    var update: ?[]const u8 = null;
    var draw: ?[]const u8 = null;
    var update_v: Value = Value.empty;
    var draw_v: Value = Value.empty;
    var rate = g.rate;
    var budget = g.budget;
    var maxsteps = g.maxsteps;
    var blur = g.pause_on_blur;
    var scale = g.scale_milli;
    var time: ?u64 = null;
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const o = try it.str(args[i]);
        const v = args[i + 1];
        if (eq(o, "-update")) {
            update = try it.str(v);
            update_v = v;
        } else if (eq(o, "-draw")) {
            draw = try it.str(v);
            draw_v = v;
        } else if (eq(o, "-rate")) {
            const n = try it.int(v);
            if (n < 1 or n > 1000) return it.failWords(&.{ "ZTK", "GAME", "RATE" }, "expected a rate from 1 to 1000 but got \"{d}\"", .{n});
            rate = @intCast(n);
        } else if (eq(o, "-budget")) {
            const n = try it.int(v);
            if (n < 0) return it.failWords(&.{ "ZTK", "GAME", "BUDGET" }, "expected a count of 0 or more but got \"{d}\"", .{n});
            budget = @intCast(n);
        } else if (eq(o, "-scale")) {
            const f = try it.real(v);
            if (!(f >= 0 and f <= 16)) return it.failWords(&.{ "ZTK", "GAME", "SCALE" }, "expected a scale from 0 to 16 but got \"{s}\"", .{try it.str(v)});
            scale = @intFromFloat(@round(f * 1000));
        } else if (eq(o, "-time")) {
            const n = try it.int(v);
            if (n < 0) return it.failWords(&.{ "ZTK", "GAME", "TIME" }, "expected a count of 0 or more but got \"{d}\"", .{n});
            time = @intCast(n);
        } else if (eq(o, "-maxsteps")) {
            const n = try it.int(v);
            if (n < 1 or n > 100) return it.failWords(&.{ "ZTK", "GAME", "MAXSTEPS" }, "expected a count from 1 to 100 but got \"{d}\"", .{n});
            maxsteps = @intCast(n);
        } else if (eq(o, "-pauseonblur")) {
            blur = try parseBool(it, v);
        } else return it.failWords(&.{ "TCL", "LOOKUP", "OPTION", o }, "bad option \"{s}\": must be -budget, -draw, -maxsteps, -pauseonblur, -rate, -scale, -time, or -update", .{o});
    }
    const gpa = app.gpa;
    if (update) |u| {
        const copy = try gpa.dupe(u8, u);
        gpa.free(g.update);
        g.update = copy;
        try swapHeld(it, &g.update_held, update_v);
    }
    if (draw) |d| {
        try swapHeld(it, &g.draw_held, draw_v);
        const copy = try gpa.dupe(u8, d);
        gpa.free(g.draw);
        g.draw = copy;
    }
    g.rate = rate;
    g.budget = budget;
    g.maxsteps = maxsteps;
    g.pause_on_blur = blur;
    g.scale_milli = scale;
    if (time) |n| g.time = n;
    if (!g.running) {
        g.running = true;
        g.paused = false;
        g.auto = false;
        g.dropped = 0;
        g.frames = 0;
        g.acc = 0;
        g.acc_milli = 0;
        g.last_us = app.platform.nowUs();
        g.requested_us = -1;
        schedule(app, g, g.last_us);
    }
    return Value.empty;
}

fn info(app: *App, it: *ztcl.Interp, g: *Game) ztcl.Error!Value {
    return ztcl.value.newList(it.alloc(), &.{
        .{ .str = "running" }, .{ .int = @intFromBool(g.running) },
        .{ .str = "paused" },  .{ .int = @intFromBool(g.paused) },
        .{ .str = "rate" },    .{ .int = g.rate },
        .{ .str = "time" },    .{ .int = @intCast(g.time) },
        // The time of the game in seconds, with the part of a step.
        .{ .str = "seconds" }, .{ .double = (@as(f64, @floatFromInt(g.time)) + @as(f64, @floatFromInt(g.acc)) / unit) / @as(f64, @floatFromInt(g.rate)) },
        .{ .str = "scale" },   .{ .double = @as(f64, @floatFromInt(g.scale_milli)) / 1000 },
        .{ .str = "dropped" }, .{ .int = @intCast(g.dropped) },
        .{ .str = "frames" },  .{ .int = @intCast(g.frames) },
        .{ .str = "seed" },    .{ .int = g.seed },
        .{ .str = "store" },   .{ .str = storeName(storeAt(app)) },
        .{ .str = "pads" },    .{ .int = 0 },
        .{ .str = "sound" },   .{ .int = 0 },
        .{ .str = "tilt" },    .{ .int = 0 },
        .{ .str = "haptics" }, .{ .int = 0 },
    });
}

// ---- Random numbers ----

/// The next number of splitmix64.
pub fn next(state: *u64) u64 {
    state.* +%= 0x9E3779B97F4A7C15;
    var z = state.*;
    z = (z ^ (z >> 30)) *% 0xBF58476D1CE4E5B9;
    z = (z ^ (z >> 27)) *% 0x94D049BB133111EB;
    return z ^ (z >> 31);
}

/// A number from 0 to n - 1, each with the same chance.
fn below(state: *u64, n: u64) u64 {
    const threshold = (@as(u64, 0) -% n) % n;
    while (true) {
        const r = next(state);
        if (r >= threshold) return r % n;
    }
}

fn cmdRandom(g: *Game, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len == 0) return .{ .double = @as(f64, @floatFromInt(next(&g.rng) >> 11)) * 0x1p-53 };
    if (args.len == 2 and eq(try it.str(args[0]), "-seed")) {
        const s = try it.int(args[1]);
        g.seed = s;
        g.rng = @bitCast(s);
        return Value.empty;
    }
    if (args.len != 2) return it.wrongArgs("ztk::game random ?min max? | ztk::game random -seed n");
    const ai = args[0].asInt();
    const bi = args[1].asInt();
    if (ai != null and bi != null) {
        const lo = ai.?;
        const hi = bi.?;
        if (lo > hi) return it.failWords(&.{ "ZTK", "GAME", "RANGE" }, "min {d} is above max {d}", .{ lo, hi });
        const span: u64 = @intCast(@as(i128, hi) - @as(i128, lo));
        const r = if (span == std.math.maxInt(u64)) next(&g.rng) else below(&g.rng, span + 1);
        return .{ .int = @intCast(@as(i128, lo) + @as(i128, r)) };
    }
    const lo = try it.real(args[0]);
    const hi = try it.real(args[1]);
    if (!(lo <= hi) or !std.math.isFinite(lo) or !std.math.isFinite(hi)) return it.failWords(&.{ "ZTK", "GAME", "RANGE" }, "expected finite numbers with min not above max", .{});
    const u = @as(f64, @floatFromInt(next(&g.rng) >> 11)) * 0x1p-53;
    return .{ .double = lo + u * (hi - lo) };
}

// ---- Actions and axes ----

fn checkName(it: *ztcl.Interp, name: []const u8, kind: []const u8) ztcl.Error!void {
    if (name.len == 0 or name.len > 64) return it.failWords(&.{ "ZTK", "GAME", "NAME" }, "bad {s} name \"{s}\": must be 1 to 64 bytes", .{ kind, name });
}

fn keysOf(it: *ztcl.Interp, gpa: std.mem.Allocator, v: Value) ztcl.Error![]u32 {
    const items = try it.list(v);
    if (items.len > input.max_keys) return it.failWords(&.{ "ZTK", "GAME", "KEY" }, "too many keys: at most {d}", .{input.max_keys});
    const out = try gpa.alloc(u32, items.len);
    errdefer gpa.free(out);
    for (items, out) |item, *k| {
        const name = try it.str(item);
        k.* = input.keyOf(name) orelse return it.failWords(&.{ "ZTK", "GAME", "KEY", name }, "bad key \"{s}\"", .{name});
    }
    return out;
}

fn zonesOf(it: *ztcl.Interp, gpa: std.mem.Allocator, v: Value) ztcl.Error![]input.Zone {
    const items = try it.list(v);
    if (items.len > 16) return it.failWords(&.{ "ZTK", "GAME", "ZONE" }, "too many zones: at most 16", .{});
    const out = try gpa.alloc(input.Zone, items.len);
    errdefer gpa.free(out);
    for (items, out) |item, *z| {
        const name = try it.str(item);
        if (input.zoneOf(name)) |found| {
            z.* = found;
            continue;
        }
        const box = it.list(item) catch &.{};
        if (box.len == 4) {
            var b: [4]f64 = undefined;
            var ok = true;
            for (box, &b) |c, *f| f.* = it.real(c) catch {
                ok = false;
                break;
            };
            if (ok and b[0] < b[2] and b[1] < b[3]) {
                z.* = .{ .box = b };
                continue;
            }
        }
        return it.failWords(&.{ "ZTK", "GAME", "ZONE", name }, "bad zone \"{s}\": must be tap, left-half, right-half, left-third, middle-third, right-third, swipe-up, swipe-down, swipe-left, swipe-right, or a box {{x0 y0 x1 y1}}", .{name});
    }
    return out;
}

fn cmdAction(app: *App, g: *Game, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len == 0) {
        const out = try it.alloc().alloc(Value, g.input.actions.items.len);
        for (g.input.actions.items, out) |a, *v| v.* = .{ .str = try it.alloc().dupe(u8, a.name) };
        return ztcl.value.newList(it.alloc(), out);
    }
    const name = try it.str(args[0]);
    try checkName(it, name, "action");
    if (args.len == 1) {
        const a = g.input.findAction(name) orelse return it.failWords(&.{ "ZTK", "GAME", "ACTION", name }, "no action \"{s}\"", .{name});
        const al = it.alloc();
        return ztcl.value.newList(al, &.{
            .{ .str = "-keys" },  .{ .str = try al.dupe(u8, a.keys_text) },
            .{ .str = "-touch" }, .{ .str = try al.dupe(u8, a.touch_text) },
            .{ .str = "-pad" },   .{ .str = try al.dupe(u8, a.pad_text) },
        });
    }
    if ((args.len - 1) % 2 != 0) return it.wrongArgs("ztk::game action name ?-keys keys? ?-touch zones? ?-pad buttons?");
    const gpa = app.gpa;
    var a: input.Action = .{ .name = try gpa.dupe(u8, name) };
    var done = false;
    defer if (!done) a.free(gpa);
    var i: usize = 1;
    while (i < args.len) : (i += 2) {
        const o = try it.str(args[i]);
        const v = args[i + 1];
        if (eq(o, "-keys")) {
            gpa.free(a.keys);
            a.keys = &.{};
            a.keys = try keysOf(it, gpa, v);
            gpa.free(a.keys_text);
            a.keys_text = try gpa.dupe(u8, try it.str(v));
        } else if (eq(o, "-touch")) {
            gpa.free(a.zones);
            a.zones = &.{};
            a.zones = try zonesOf(it, gpa, v);
            gpa.free(a.touch_text);
            a.touch_text = try gpa.dupe(u8, try it.str(v));
        } else if (eq(o, "-pad")) {
            _ = try it.list(v);
            gpa.free(a.pad_text);
            a.pad_text = try gpa.dupe(u8, try it.str(v));
        } else return it.failWords(&.{ "TCL", "LOOKUP", "OPTION", o }, "bad option \"{s}\": must be -keys, -pad, or -touch", .{o});
    }
    g.input.setAction(gpa, a) catch |e| switch (e) {
        error.TooMany => return it.failWords(&.{ "ZTK", "GAME", "ACTION" }, "too many actions: at most {d}", .{input.max_actions}),
        error.OutOfMemory => return error.OutOfMemory,
    };
    done = true;
    return Value.empty;
}

fn cmdAxis(app: *App, g: *Game, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len == 0) return it.wrongArgs("ztk::game axis name ?-keys {{negative positive}}? ?-drag x|y? ?-pad axis? ?-tilt x|y?");
    const name = try it.str(args[0]);
    try checkName(it, name, "axis");
    if (args.len == 1) {
        const a = g.input.findAxis(name) orelse return it.failWords(&.{ "ZTK", "GAME", "AXIS", name }, "no axis \"{s}\"", .{name});
        return .{ .double = a.value };
    }
    if ((args.len - 1) % 2 != 0) return it.wrongArgs("ztk::game axis name ?-keys {{negative positive}}? ?-drag x|y? ?-pad axis? ?-tilt x|y?");
    const gpa = app.gpa;
    var a: input.Axis = .{ .name = try gpa.dupe(u8, name) };
    var done = false;
    defer if (!done) a.free(gpa);
    var i: usize = 1;
    while (i < args.len) : (i += 2) {
        const o = try it.str(args[i]);
        const v = args[i + 1];
        const text = try it.str(v);
        if (eq(o, "-keys")) {
            const two = try it.list(v);
            if (two.len != 2) return it.failWords(&.{ "ZTK", "GAME", "KEY" }, "-keys of an axis must be a list of two: the negative keys and the positive keys", .{});
            gpa.free(a.neg);
            a.neg = &.{};
            a.neg = try keysOf(it, gpa, two[0]);
            gpa.free(a.pos);
            a.pos = &.{};
            a.pos = try keysOf(it, gpa, two[1]);
            gpa.free(a.keys_text);
            a.keys_text = try gpa.dupe(u8, text);
        } else if (eq(o, "-drag")) {
            a.drag = if (eq(text, "x")) .x else if (eq(text, "y")) .y else if (text.len == 0) .none else return it.failWords(&.{ "ZTK", "GAME", "DRAG", text }, "bad drag \"{s}\": must be x or y", .{text});
            gpa.free(a.drag_text);
            a.drag_text = try gpa.dupe(u8, text);
        } else if (eq(o, "-pad")) {
            gpa.free(a.pad_text);
            a.pad_text = try gpa.dupe(u8, text);
        } else if (eq(o, "-tilt")) {
            if (!eq(text, "x") and !eq(text, "y") and text.len != 0) return it.failWords(&.{ "ZTK", "GAME", "TILT", text }, "bad tilt \"{s}\": must be x or y", .{text});
            gpa.free(a.tilt_text);
            a.tilt_text = try gpa.dupe(u8, text);
        } else return it.failWords(&.{ "TCL", "LOOKUP", "OPTION", o }, "bad option \"{s}\": must be -drag, -keys, -pad, or -tilt", .{o});
    }
    g.input.setAxis(gpa, a) catch |e| switch (e) {
        error.TooMany => return it.failWords(&.{ "ZTK", "GAME", "AXIS" }, "too many axes: at most {d}", .{input.max_actions}),
        error.OutOfMemory => return error.OutOfMemory,
    };
    done = true;
    return Value.empty;
}

fn pointers(it: *ztcl.Interp, g: *Game) ztcl.Error!Value {
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(Value) = .empty;
    for (g.input.pointers) |p| {
        if (!p.used) continue;
        // A pointer shows from the step after its press.
        if (p.down_since_latch) continue;
        try out.append(a, try ztcl.value.newList(a, &.{
            .{ .str = "id" },    .{ .int = p.id },
            .{ .str = "x" },     .{ .double = p.x },
            .{ .str = "y" },     .{ .double = p.y },
            .{ .str = "state" }, .{ .str = @tagName(p.state) },
        }));
    }
    return ztcl.value.newList(a, out.items);
}

// ---- Saves ----

/// The place of the saves: a folder of the host with the `io` of the
/// app, or no `io` for the saves in memory. The folder of a phone
/// backend (`platform.app_data`), or the folder of the saves of a game
/// that the ztk program finds on a desktop (`App.game_data`), needs no
/// capability: it is the data folder of the app. When the program found
/// none, `missing` has the cause, and a save gives it as an error; the
/// saves never go to the current folder (ztk#946). An embedder with no
/// folder writes to the root folder of the file commands in a jail with
/// the capability `file`, and else keeps the saves in memory for the run.
const StoreAt = struct { io: ?std.Io, dir: []const u8, missing: []const u8 = "" };

fn storeAt(app: *App) StoreAt {
    const memory: StoreAt = .{ .io = null, .dir = "" };
    if (comptime !store.has_fs) return memory;
    const io = app.io orelse return memory;
    if (app.platform.app_data.len > 0) return .{ .io = io, .dir = app.platform.app_data };
    if (app.game_data.len > 0) return .{ .io = io, .dir = app.game_data };
    if (app.game_data_missing.len > 0) return .{ .io = null, .dir = "", .missing = app.game_data_missing };
    const it = app.it;
    if (it.capabilities & @backingInt(ztcl.interp.Capability.file) == 0) return memory;
    if (!it.fs.host and it.fs.path.len > 0) return .{ .io = io, .dir = it.fs.path };
    return memory;
}

/// `files`, `memory`, or `none` (no folder: a save gives an error).
fn storeName(at: StoreAt) []const u8 {
    if (at.missing.len > 0) return "none";
    return if (at.io != null) "files" else "memory";
}

fn saveName(it: *ztcl.Interp, v: Value) ztcl.Error![]const u8 {
    const name = try it.str(v);
    if (!store.validName(name)) return it.failWords(&.{ "ZTK", "GAME", "SAVE", "NAME" }, "bad save name \"{s}\": must be 1 to 64 characters of a-z, 0-9, _, and -", .{name});
    return name;
}

fn dictItems(it: *ztcl.Interp, v: Value) ztcl.Error![]const Value {
    const items = try it.list(v);
    if (items.len % 2 != 0) return it.failCode("TCL VALUE DICTIONARY", "missing value to go with key", .{});
    return items;
}

fn cmdSave(app: *App, g: *Game, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len != 2) return it.wrongArgs("ztk::game save name dict");
    const name = try saveName(it, args[0]);
    const items = try dictItems(it, args[1]);
    const text = try it.str(try ztcl.value.newList(it.alloc(), items));
    const at = storeAt(app);
    if (at.missing.len > 0) return it.failWords(&.{ "ZTK", "GAME", "SAVE", "FOLDER" }, "cannot save \"{s}\": {s}", .{ name, at.missing });
    g.saves.write(app.gpa, at.io, at.dir, name, text) catch |e| return switch (e) {
        error.BadName => unreachable,
        error.TooLarge => it.failWords(&.{ "ZTK", "GAME", "SAVE", "SIZE" }, "the save \"{s}\" has more than {d} bytes", .{ name, store.max_bytes }),
        error.TooMany => it.failWords(&.{ "ZTK", "GAME", "SAVE", "COUNT" }, "too many saves: at most {d}", .{store.max_saves}),
        error.OutOfMemory => error.OutOfMemory,
        error.Io => it.failWords(&.{ "ZTK", "GAME", "SAVE", "IO" }, "cannot write the save \"{s}\"", .{name}),
    };
    return Value.empty;
}

fn cmdLoad(app: *App, g: *Game, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1 or args.len > 2) return it.wrongArgs("ztk::game load name ?default?");
    const name = try saveName(it, args[0]);
    const defaults: []const Value = if (args.len == 2) try dictItems(it, args[1]) else &.{};
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(Value) = .empty;
    try out.appendSlice(a, defaults);
    const at = storeAt(app);
    const text = g.saves.read(app.gpa, at.io, at.dir, name) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => null,
    };
    const saved_text = text orelse return ztcl.value.newList(a, out.items);
    defer app.gpa.free(saved_text);
    // The text of the file is data: a list, and never a script.
    const copy = try a.dupe(u8, saved_text);
    const saved = (Value{ .str = copy }).asList(a) catch return ztcl.value.newList(a, out.items);
    if (saved.len % 2 != 0) return ztcl.value.newList(a, out.items);
    var i: usize = 0;
    while (i < saved.len) : (i += 2) {
        const k = try it.str(saved[i]);
        var found = false;
        var j: usize = 0;
        while (j < out.items.len) : (j += 2) {
            if (eq(try it.str(out.items[j]), k)) {
                out.items[j + 1] = saved[i + 1];
                found = true;
                break;
            }
        }
        if (!found) try out.appendSlice(a, saved[i .. i + 2]);
    }
    return ztcl.value.newList(a, out.items);
}

/// `ztk::priv::gameview PATH X Y W H`: the view of the loop and of the
/// zones, from `game view` (library/game.tcl). X and Y are the origin of
/// the game inside the toplevel, and W and H its logical size, or 0.
pub fn cmdView(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len != 6) return it.wrongArgs("ztk::priv::gameview path x y w h");
    const g = ensure(app) catch return error.OutOfMemory;
    const path = try it.str(argv[1]);
    const w = app.find(path) orelse return it.failWords(&.{ "TK", "LOOKUP", "WINDOW", path }, "bad window path name \"{s}\"", .{path});
    if (!w.isToplevel()) return it.failWords(&.{ "ZTK", "GAME", "VIEW" }, "\"{s}\" is not a toplevel", .{path});
    var nums: [4]i32 = undefined;
    for (argv[2..6], &nums) |v, *n| n.* = @intCast(std.math.clamp(try it.int(v), 0, 1 << 20));
    const copy = try app.gpa.dupe(u8, path);
    app.gpa.free(g.view);
    g.view = copy;
    g.origin_x = nums[0];
    g.origin_y = nums[1];
    g.size_w = nums[2];
    g.size_h = nums[3];
    return Value.empty;
}

test "game: splitmix64 gives the published first numbers of seed 0" {
    var s: u64 = 0;
    try std.testing.expectEqual(@as(u64, 0xE220A8397B1DCDAF), next(&s));
    try std.testing.expectEqual(@as(u64, 0x6E789E6AA1B965F4), next(&s));
}

test "game: a range gives each value and no other" {
    var s: u64 = 7;
    var seen: [6]bool = @splat(false);
    for (0..600) |_| {
        const r = below(&s, 6);
        try std.testing.expect(r < 6);
        seen[r] = true;
    }
    for (seen) |b| try std.testing.expect(b);
}
