//! `ztk::animate` and `ztk::clock`. An option animation moves one or more
//! options of a widget from their values at the start to the given end
//! values. Each frame computes the eased progress from the time of the
//! frame and writes the value into the option, as `configure` does, with
//! no Tcl script. A color moves in sRGB space. A screen distance or an
//! integer moves as a rounded number, and any other option with a number
//! value moves as a number. A new animation of the same option of the
//! same widget starts from the shown value and takes the option out of
//! the old animation. The `-command` script runs as an idle callback
//! after the frame that showed the end value.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const easing = @import("base/easing.zig");
const options = @import("options.zig");
const widget_mod = @import("widget.zig");
const anim = @import("anim.zig");
const scene = @import("scene.zig");
const style_mod = @import("style.zig");
const App = @import("app.zig").App;
const Widget = widget_mod.Widget;
const Value = ztcl.Value;

const Kind = enum { color, int, number };

const Track = struct {
    spec: usize,
    kind: Kind,
    from: [4]f64,
    to: [4]f64,
};

pub const OptAnim = struct {
    id: u32,
    widget: *Widget,
    tracks: std.ArrayListUnmanaged(Track) = .empty,
    start_us: i64,
    duration_ms: u32,
    delay_ms: u32,
    timing: easing.Timing,
    /// The count of runs. 0 is no end.
    repeat: u32,
    /// The time of `pause`, or null.
    paused_at: ?i64 = null,
    /// Owned. Empty for no command.
    command: []u8 = &.{},
    done: bool = false,

    fn deinit(a: *OptAnim, gpa: std.mem.Allocator) void {
        a.tracks.deinit(gpa);
        gpa.free(a.command);
    }
};

pub const State = struct {
    list: std.ArrayListUnmanaged(OptAnim) = .empty,
    /// The animations of canvas items.
    items: std.ArrayListUnmanaged(canvas.ItemAnim) = .empty,
    /// The scripts of `ztk::animate next`, in the order of their calls.
    calls: std.ArrayListUnmanaged(Call) = .empty,
    /// The calls of the frame that runs, for `cancel` from inside a script.
    due_now: []Call = &.{},
    /// The time of the frame whose scripts run, or null.
    frame_us: ?i64 = null,
    /// The toplevel of the frame whose scripts run, or null.
    frame_top: ?*const Widget = null,
    next_id: u32 = 1,

    pub fn deinit(s: *State, gpa: std.mem.Allocator) void {
        for (s.list.items) |*a| a.deinit(gpa);
        s.list.deinit(gpa);
        for (s.items.items) |*a| a.deinit(gpa);
        s.items.deinit(gpa);
        for (s.calls.items) |c| gpa.free(c.script);
        s.calls.deinit(gpa);
    }
};

/// A script of `ztk::animate next`. It runs one time, at the next frame.
const Call = struct {
    id: u32,
    /// Owned.
    script: []u8,
    /// The time of the frame whose script asked, or null. With a clock
    /// that stands, this call waits until the time is another one.
    asked_us: ?i64 = null,
    /// The toplevel of the frame whose script asked, or null. Each toplevel
    /// has frames of its own, so this call waits for the next frame of the
    /// same one. With no window for it any more, each frame runs the call.
    top: ?*const Widget = null,
};

/// Longer than a frame of a slow screen or of a slow app.
const late_us = 100_000;

/// The index of a call of `next` by its id text, or null.
fn findCall(app: *App, text: []const u8) ?usize {
    if (!std.mem.startsWith(u8, text, "anim#")) return null;
    const id = std.fmt.parseInt(u32, text[5..], 10) catch return null;
    for (app.opt_anims.calls.items, 0..) |c, i| if (c.id == id) return i;
    return null;
}

/// Runs the scripts of `ztk::animate next` with the time of the frame in
/// milliseconds as one more word. A script that asks again from inside
/// gets the frame after this one. Returns true when a script waits.
fn runCalls(app: *App, top: *const Widget, now_us: i64) bool {
    const s = &app.opt_anims;
    if (s.calls.items.len == 0) return false;
    const runs = app.platform.clockRuns();
    var due: std.ArrayListUnmanaged(Call) = .empty;
    var k: usize = 0;
    while (k < s.calls.items.len) {
        const c = s.calls.items[k];
        // A hidden window can get no frames for a long time, so the frame of
        // another one runs the call when its own is late.
        const late = if (c.asked_us) |a| now_us - a > late_us else true;
        const other = if (c.top) |t| t != top and !late and app.winOf(t) != null else false;
        if (other or (!runs and c.asked_us != null and c.asked_us.? == now_us)) {
            k += 1;
            continue;
        }
        due.append(app.gpa, c) catch return true;
        _ = s.calls.orderedRemove(k);
    }
    defer {
        for (due.items) |c| app.gpa.free(c.script);
        due.deinit(app.gpa);
    }
    // A script can call `update`, which runs a frame inside of this one.
    // The frame outside goes on with its own time and its own calls.
    const outer_us = s.frame_us;
    const outer_due = s.due_now;
    const outer_top = s.frame_top;
    s.frame_us = now_us;
    defer s.frame_us = outer_us;
    defer s.frame_top = outer_top;
    defer s.due_now = outer_due;
    const ms: Value = .{ .int = @divTrunc(now_us, 1000) };
    for (due.items) |*c| {
        // A script of this frame can cancel a later one of it.
        if (c.script.len == 0) continue;
        const text = std.fmt.allocPrint(app.gpa, "{s} {d}", .{ c.script, ms.int }) catch continue;
        defer app.gpa.free(text);
        s.due_now = due.items;
        s.frame_us = now_us;
        s.frame_top = top;
        app.callback(text);
    }
    return s.calls.items.len > 0;
}

const canvas = @import("canvas/canvas.zig");

/// The index of an item animation by its id text, or null.
fn findItemId(app: *App, text: []const u8) ?usize {
    if (!std.mem.startsWith(u8, text, "anim#")) return null;
    const id = std.fmt.parseInt(u32, text[5..], 10) catch return null;
    for (app.opt_anims.items.items, 0..) |a, i| if (a.id == id) return i;
    return null;
}

fn valueOf(w: *Widget, it: *ztcl.Interp, spec: usize, kind: Kind) ztcl.Error![4]f64 {
    const text = try options.textOf(w, it, spec);
    return parseAs(text, kind) orelse .{ 0, 0, 0, 0 };
}

fn parseAs(text: []const u8, kind: Kind) ?[4]f64 {
    switch (kind) {
        .color => {
            const c = geom.Color.parseTk(text) orelse return null;
            return .{ @floatFromInt(c.r), @floatFromInt(c.g), @floatFromInt(c.b), @floatFromInt(c.a) };
        },
        .int, .number => {
            const v = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " ")) catch return null;
            if (std.math.isNan(v) or std.math.isInf(v)) return null;
            return .{ v, 0, 0, 0 };
        },
    }
}

fn kindOf(t: options.Type) Kind {
    return switch (t) {
        .color => .color,
        .pixels, .int => .int,
        else => .number,
    };
}

/// The text of a value of a track at a progress.
fn textAt(a: std.mem.Allocator, tr: *const Track, p: f32) ![]const u8 {
    var v: [4]f64 = undefined;
    for (&v, tr.from, tr.to) |*o, f, t| o.* = f + (t - f) * p;
    switch (tr.kind) {
        .color => {
            const c: geom.Color = .{ .r = byte(v[0]), .g = byte(v[1]), .b = byte(v[2]), .a = byte(v[3]) };
            var buf: [7]u8 = undefined;
            return a.dupe(u8, c.formatTk(&buf));
        },
        .int => return std.fmt.allocPrint(a, "{d}", .{@as(i64, @intFromFloat(@round(std.math.clamp(v[0], -1e9, 1e9))))}),
        .number => return std.fmt.allocPrint(a, "{d}", .{v[0]}),
    }
}

fn byte(v: f64) u8 {
    return @intFromFloat(std.math.clamp(@round(v), 0, 255));
}

fn parseTiming(it: *ztcl.Interp, v: Value) ztcl.Error!easing.Timing {
    const words = try it.list(v);
    if (words.len == 0) return it.fail("bad easing \"\": must be linear, ease, ease-in, ease-out, ease-in-out, cubic-bezier, steps, or spring", .{});
    const name = try it.str(words[0]);
    const nums = struct {
        fn get(it2: *ztcl.Interp, ws: []const Value, out: []f32) ztcl.Error!usize {
            var n: usize = 0;
            for (ws) |x| {
                if (n == out.len) break;
                const t = try it2.str(x);
                out[n] = std.fmt.parseFloat(f32, t) catch return it2.fail("expected floating-point number but got \"{s}\"", .{t});
                n += 1;
            }
            return n;
        }
    }.get;
    if (std.mem.eql(u8, name, "linear")) return .linear;
    if (std.mem.eql(u8, name, "ease")) return easing.Timing.ease;
    if (std.mem.eql(u8, name, "ease-in")) return easing.Timing.ease_in;
    if (std.mem.eql(u8, name, "ease-out")) return easing.Timing.ease_out;
    if (std.mem.eql(u8, name, "ease-in-out")) return easing.Timing.ease_in_out;
    if (std.mem.eql(u8, name, "cubic-bezier")) {
        var p: [4]f32 = undefined;
        if (try nums(it, words[1..], &p) != 4) return it.fail("cubic-bezier needs 4 numbers", .{});
        return .{ .cubic = .{ std.math.clamp(p[0], 0, 1), p[1], std.math.clamp(p[2], 0, 1), p[3] } };
    }
    if (std.mem.eql(u8, name, "spring")) {
        var p = [3]f32{ 100, 10, 1 };
        _ = try nums(it, words[1..], &p);
        for (&p) |*x| x.* = std.math.clamp(x.*, 0.01, 100000);
        return .{ .spring = p };
    }
    if (std.mem.eql(u8, name, "steps")) {
        if (words.len < 2) return it.fail("steps needs a count", .{});
        var p: [1]f32 = undefined;
        _ = try nums(it, words[1..2], &p);
        var pos: easing.StepPos = .jump_end;
        if (words.len > 2) {
            const w = try it.str(words[2]);
            pos = if (std.mem.eql(u8, w, "jump-start") or std.mem.eql(u8, w, "start")) .jump_start else if (std.mem.eql(u8, w, "jump-none")) .jump_none else if (std.mem.eql(u8, w, "jump-both")) .jump_both else .jump_end;
        }
        return .{ .steps = .{ .n = @intFromFloat(std.math.clamp(p[0], 1, 1000)), .pos = pos } };
    }
    return it.fail("bad easing \"{s}\": must be linear, ease, ease-in, ease-out, ease-in-out, cubic-bezier, steps, or spring", .{name});
}

fn findId(app: *App, it: *ztcl.Interp, v: Value) ztcl.Error!usize {
    const text = try it.str(v);
    if (std.mem.startsWith(u8, text, "anim#")) {
        if (std.fmt.parseInt(u32, text[5..], 10)) |id| {
            for (app.opt_anims.list.items, 0..) |a, i| if (a.id == id) return i;
        } else |_| {}
    }
    return it.fail("animation \"{s}\" doesn't exist", .{text});
}

fn lenUs(a: *const OptAnim) i64 {
    const d: i64 = switch (a.timing) {
        .spring => |p| @intFromFloat(easing.springDuration(p) * 1_000_000),
        else => @as(i64, a.duration_ms) * 1000,
    };
    return @max(d, 1);
}

/// `ztk::animate target ?-option value ...?` and its subcommands.
pub fn cmdAnimate(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    const usage = "ztk::animate target ?-option value ...? ?-duration ms? ?-easing name? ?-delay ms? ?-repeat count? ?-command script?";
    if (argv.len < 2) return it.wrongArgs(usage);
    const first = try it.str(argv[1]);
    const now = app.platform.nowUs();
    if (first.len > 0 and first[0] != '.') {
        if (std.mem.eql(u8, first, "cancel") or std.mem.eql(u8, first, "pause") or std.mem.eql(u8, first, "resume")) {
            if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::animate {s} id\"", .{first});
            // A call of `next` has no pause: it is gone after one frame.
            if (first[0] == 'c') {
                const text = try it.str(argv[2]);
                if (findCall(app, text)) |k| {
                    app.gpa.free(app.opt_anims.calls.items[k].script);
                    _ = app.opt_anims.calls.orderedRemove(k);
                    return Value.empty;
                }
                if (std.mem.startsWith(u8, text, "anim#")) if (std.fmt.parseInt(u32, text[5..], 10)) |id| {
                    for (app.opt_anims.due_now) |*c| if (c.id == id) {
                        app.gpa.free(c.script);
                        c.script = &.{};
                        return Value.empty;
                    };
                } else |_| {};
            }
            if (findItemId(app, try it.str(argv[2]))) |k| {
                const a = &app.opt_anims.items.items[k];
                switch (first[0]) {
                    'c' => {
                        a.deinit(app.gpa);
                        _ = app.opt_anims.items.orderedRemove(k);
                    },
                    'p' => if (a.paused_at == null) {
                        a.paused_at = now;
                    },
                    else => if (a.paused_at) |p| {
                        a.start_us += now - p;
                        a.paused_at = null;
                        app.requestFrame();
                    },
                }
                return Value.empty;
            }
            const i = try findId(app, it, argv[2]);
            const a = &app.opt_anims.list.items[i];
            switch (first[0]) {
                'c' => {
                    a.deinit(app.gpa);
                    _ = app.opt_anims.list.orderedRemove(i);
                },
                'p' => if (a.paused_at == null) {
                    a.paused_at = now;
                },
                else => if (a.paused_at) |p| {
                    a.start_us += now - p;
                    a.paused_at = null;
                    app.requestFrame();
                },
            }
            return Value.empty;
        }
        if (std.mem.eql(u8, first, "next")) {
            if (argv.len != 3) return it.wrongArgs("ztk::animate next script");
            const script = try app.gpa.dupe(u8, try it.str(argv[2]));
            errdefer app.gpa.free(script);
            const id = app.opt_anims.next_id;
            try app.opt_anims.calls.append(app.gpa, .{ .id = id, .script = script, .asked_us = app.opt_anims.frame_us, .top = app.opt_anims.frame_top });
            app.opt_anims.next_id += 1;
            app.requestFrame();
            return .{ .str = try std.fmt.allocPrint(it.alloc(), "anim#{d}", .{id}) };
        }
        if (std.mem.eql(u8, first, "info")) {
            const al = it.alloc();
            if (argv.len == 2) {
                var out: std.ArrayListUnmanaged(Value) = .empty;
                for (app.opt_anims.list.items) |a| try out.append(al, .{ .str = try std.fmt.allocPrint(al, "anim#{d}", .{a.id}) });
                for (app.opt_anims.items.items) |a| try out.append(al, .{ .str = try std.fmt.allocPrint(al, "anim#{d}", .{a.id}) });
                for (app.opt_anims.calls.items) |c| try out.append(al, .{ .str = try std.fmt.allocPrint(al, "anim#{d}", .{c.id}) });
                return ztcl.value.wrapList(al, try out.toOwnedSlice(al));
            }
            if (argv.len != 3) return it.wrongArgs("ztk::animate info ?id?");
            if (findCall(app, try it.str(argv[2])) != null) return ztcl.value.newList(al, &.{
                .{ .str = "-target" },  Value.empty,
                .{ .str = "-state" },   .{ .str = "waiting" },
                .{ .str = "-elapsed" }, .{ .int = 0 },
            });
            if (findItemId(app, try it.str(argv[2]))) |k| {
                const a = &app.opt_anims.items.items[k];
                const state = if (a.paused_at != null) "paused" else if (now - a.start_us < @as(i64, a.delay_ms) * 1000) "waiting" else "running";
                const elapsed = (a.paused_at orelse now) - a.start_us - @as(i64, a.delay_ms) * 1000;
                const target = try std.fmt.allocPrint(al, "{s} {d}", .{ a.canvas.path, a.item });
                const items = [_]Value{
                    .{ .str = "-target" },  .{ .str = target },
                    .{ .str = "-state" },   .{ .str = state },
                    .{ .str = "-elapsed" }, .{ .int = @divTrunc(@max(elapsed, 0), 1000) },
                };
                return ztcl.value.newList(al, &items);
            }
            const a = &app.opt_anims.list.items[try findId(app, it, argv[2])];
            const state = if (a.paused_at != null) "paused" else if (now - a.start_us < @as(i64, a.delay_ms) * 1000) "waiting" else "running";
            const elapsed = (a.paused_at orelse now) - a.start_us - @as(i64, a.delay_ms) * 1000;
            const items = [_]Value{
                .{ .str = "-target" },  .{ .str = try al.dupe(u8, a.widget.path) },
                .{ .str = "-state" },   .{ .str = state },
                .{ .str = "-elapsed" }, .{ .int = @divTrunc(@max(elapsed, 0), 1000) },
            };
            return ztcl.value.newList(al, &items);
        }
        if (std.mem.eql(u8, first, "reduce")) {
            if (argv.len > 3) return it.wrongArgs("ztk::animate reduce ?boolean?");
            if (argv.len == 3) {
                const t = try it.str(argv[2]);
                app.reduce_motion = options.parseBool(t) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
                app.reduce_motion_set = true;
                app.requestFrame();
            }
            return .{ .int = @intFromBool(anim.reduced(app)) };
        }
        return options.failCode(it, "TCL LOOKUP INDEX option", first, "bad option \"{s}\": must be a window path, cancel, info, next, pause, reduce, or resume", .{first});
    }
    // A canvas item: `{.c tagOrId}`.
    if (app.find(first) == null) {
        const parts = try it.list(argv[1]);
        if (parts.len == 2) if (app.find(try it.str(parts[0]))) |cw| if (canvas.isCanvas(cw)) {
            return animateCanvas(app, it, cw, parts[1], argv[2..]);
        };
    }
    const w = app.find(first) orelse return options.badWindow(it, first);
    var a: OptAnim = .{ .id = 0, .widget = w, .start_us = now, .duration_ms = 300, .delay_ms = 0, .timing = easing.Timing.ease, .repeat = 1 };
    var tracks: std.ArrayListUnmanaged(Track) = .empty;
    defer tracks.deinit(app.gpa);
    var command: []const u8 = "";
    var k: usize = 2;
    while (k < argv.len) : (k += 2) {
        const name = try it.str(argv[k]);
        if (k + 1 >= argv.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        const v = argv[k + 1];
        if (std.mem.eql(u8, name, "-duration") or std.mem.eql(u8, name, "-delay") or std.mem.eql(u8, name, "-repeat")) {
            const n = try it.int(v);
            if (n < 0) return it.fail("expected a count of 0 or more but got \"{s}\"", .{try it.str(v)});
            const c: u32 = @intCast(@min(n, 3_600_000));
            if (std.mem.eql(u8, name, "-duration")) a.duration_ms = c else if (std.mem.eql(u8, name, "-delay")) a.delay_ms = c else a.repeat = c;
        } else if (std.mem.eql(u8, name, "-easing")) {
            a.timing = try parseTiming(it, v);
        } else if (std.mem.eql(u8, name, "-command")) {
            command = try it.str(v);
        } else {
            const idx = try options.find(it, w.class.specs, name);
            var spec = idx;
            if (w.class.specs[idx].type == .synonym) spec = try options.find(it, w.class.specs, w.class.specs[idx].target);
            const kind = kindOf(w.class.specs[spec].type);
            const text = try it.str(v);
            const to = parseAs(text, kind) orelse return it.fail("can't animate {s} to \"{s}\"", .{ w.class.specs[spec].name, text });
            try tracks.append(app.gpa, .{ .spec = spec, .kind = kind, .from = try valueOf(w, it, spec, kind), .to = to });
        }
    }
    if (tracks.items.len == 0) return it.fail("no option to animate", .{});
    // A new animation of an option takes it out of the old animation.
    var i: usize = 0;
    while (i < app.opt_anims.list.items.len) {
        const o = &app.opt_anims.list.items[i];
        if (o.widget == w) {
            var j: usize = 0;
            while (j < o.tracks.items.len) {
                var hit = false;
                for (tracks.items) |t| if (t.spec == o.tracks.items[j].spec) {
                    hit = true;
                };
                if (hit) _ = o.tracks.swapRemove(j) else j += 1;
            }
            if (o.tracks.items.len == 0) {
                o.deinit(app.gpa);
                _ = app.opt_anims.list.orderedRemove(i);
                continue;
            }
        }
        i += 1;
    }
    a.id = app.opt_anims.next_id;
    app.opt_anims.next_id += 1;
    a.command = try app.gpa.dupe(u8, command);
    a.tracks = tracks;
    tracks = .empty;
    app.opt_anims.list.append(app.gpa, a) catch |e| {
        a.deinit(app.gpa);
        return e;
    };
    // The next frame paints the widget, so the frame has the animation for the render thread.
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    app.requestFrame();
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "anim#{d}", .{a.id}) };
}

/// `ztk::animate {.c tagOrId} ...`: the timing options here, the item options in the canvas.
fn animateCanvas(app: *App, it: *ztcl.Interp, w: *Widget, target: Value, args: []const Value) ztcl.Error!Value {
    _ = app;
    var timing = easing.Timing.ease;
    var duration: u32 = 300;
    var delay: u32 = 0;
    var repeat: u32 = 1;
    var command: []const u8 = "";
    var rest: std.ArrayListUnmanaged(Value) = .empty;
    var k: usize = 0;
    while (k < args.len) : (k += 2) {
        const name = try it.str(args[k]);
        if (k + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        const v = args[k + 1];
        if (std.mem.eql(u8, name, "-duration") or std.mem.eql(u8, name, "-delay") or std.mem.eql(u8, name, "-repeat")) {
            const n = try it.int(v);
            if (n < 0) return it.fail("expected a count of 0 or more but got \"{s}\"", .{try it.str(v)});
            const c: u32 = @intCast(@min(n, 3_600_000));
            if (std.mem.eql(u8, name, "-duration")) duration = c else if (std.mem.eql(u8, name, "-delay")) delay = c else repeat = c;
        } else if (std.mem.eql(u8, name, "-easing")) {
            timing = try parseTiming(it, v);
        } else if (std.mem.eql(u8, name, "-command")) {
            command = try it.str(v);
        } else {
            try rest.append(it.alloc(), args[k]);
            try rest.append(it.alloc(), v);
        }
    }
    return canvas.animateItems(w, it, target, rest.items, timing, duration, delay, repeat, command);
}

/// The option animation with this id, or null.
fn byId(app: *App, id: u32) ?*OptAnim {
    for (app.opt_anims.list.items) |*a| if (a.id == id) return a;
    return null;
}

fn remove(app: *App, id: u32) void {
    for (app.opt_anims.list.items, 0..) |*a, i| if (a.id == id) {
        a.deinit(app.gpa);
        _ = app.opt_anims.list.orderedRemove(i);
        return;
    };
}

/// Ends the option animations of a widget that goes away: the list has a
/// pointer to it.
pub fn forget(app: *App, w: *const Widget) void {
    // A call of `next` from a frame of this widget runs at any frame now.
    for (app.opt_anims.calls.items) |*c| {
        if (c.top == w) c.top = null;
    }
    if (app.opt_anims.frame_top == w) app.opt_anims.frame_top = null;
    const l = &app.opt_anims.list;
    var i = l.items.len;
    while (i > 0) {
        i -= 1;
        if (l.items[i].widget != w) continue;
        l.items[i].deinit(app.gpa);
        _ = l.orderedRemove(i);
    }
}

/// Writes the values of each option animation for a time. Returns true
/// when one still runs. A write can run a script, such as a trace of the
/// -variable of the widget, and the script can cancel or start
/// animations. So the walk goes by the ids, which grow along the list,
/// and it looks up the animation again after each write. An animation
/// that a script starts here gets its first value in the next frame.
pub fn tick(app: *App, top: *const Widget, now_us: i64) bool {
    // First, so that what a script places has its animations in this frame.
    const asked = runCalls(app, top, now_us);
    var running = canvas.tickAnims(app, now_us) or asked;
    const end = app.opt_anims.next_id;
    var id: u32 = 0;
    while (true) : (id += 1) {
        id = for (app.opt_anims.list.items) |a| {
            if (a.id >= id) break a.id;
        } else break;
        if (id >= end) return true;
        if (tickOne(app, id, now_us)) running = true;
    }
    return running;
}

/// Writes the values of one animation. Returns true when it still runs.
fn tickOne(app: *App, id: u32, now_us: i64) bool {
    const it = app.it;
    const a = byId(app, id) orelse return false;
    const w = a.widget;
    if (!w.alive()) {
        remove(app, id);
        return false;
    }
    if (a.paused_at != null) return false;
    const since = now_us - a.start_us - @as(i64, a.delay_ms) * 1000;
    const len = lenUs(a);
    var p: f32 = 0;
    var done = false;
    if (anim.reduced(app)) {
        p = 1;
        done = true;
    } else if (since >= 0) {
        const runs = @divFloor(since, len);
        if (a.repeat != 0 and runs >= a.repeat) {
            p = 1;
            done = true;
        } else {
            p = a.timing.eval(@as(f32, @floatFromInt(since - runs * len)) / @as(f32, @floatFromInt(len)));
        }
    }
    if (since >= 0 or done) {
        // A script can take a track out of the animation, so the walk is
        // over a copy.
        const tracks = app.gpa.dupe(Track, a.tracks.items) catch return true;
        defer app.gpa.free(tracks);
        for (tracks) |*tr| {
            const now = byId(app, id) orelse return false;
            const kept = for (now.tracks.items) |x| {
                if (x.spec == tr.spec) break true;
            } else false;
            if (!kept) continue;
            const text = textAt(it.alloc(), tr, p) catch continue;
            // The same value at the same time changes nothing, so no frame follows.
            const cur = options.textOf(w, it, tr.spec) catch continue;
            if (std.mem.eql(u8, cur, text)) continue;
            const d: widget_mod.Dirty = if (tr.kind == .color) .{ .style = true, .measure = false, .layout = false, .paint = true } else .{};
            options.setOne(w, it, tr.spec, text, d) catch {};
            if (!w.alive()) break;
        }
    }
    const left = byId(app, id) orelse return false;
    if (!done) return true;
    if (left.command.len > 0) _ = app.loop.addIdle(left.command) catch {};
    remove(app, id);
    return false;
}

pub const PaintMove = struct {
    anim: scene.FrameAnim,
    /// The eased progress at the time of the frame.
    now: f32,
    /// The style at the end.
    end: style_mod.Style,
};

/// The move of the paint of a widget that one option animation of colors
/// gives, for the render thread, or null. A color moves on a line, so the
/// quads of the paint now and at the end give the quads at each time.
pub fn paintMove(app: *App, w: *Widget, now_us: i64) ?PaintMove {
    if (app.opt_anims.list.items.len == 0 or anim.reduced(app)) return null;
    var found: ?*OptAnim = null;
    for (app.opt_anims.list.items) |*a| if (a.widget == w) {
        if (found != null or a.paused_at != null) return null;
        found = a;
    };
    const a = found orelse return null;
    for (a.tracks.items) |tr| if (tr.kind != .color) return null;
    const fa: scene.FrameAnim = .{
        .first = 0,
        .count = 0,
        .from = 0,
        .start_us = a.start_us,
        .delay_us = @as(i64, a.delay_ms) * 1000,
        .len_us = lenUs(a),
        .timing = a.timing,
        .iterations = @floatFromInt(a.repeat),
    };
    const s = fa.sample(now_us);
    const p = if (now_us - fa.start_us - fa.delay_us < 0) 0 else s.p orelse return null;
    if (s.done or @abs(1 - p) < 1e-3) return null;
    // The style with the end colors: the options of the end on the shown style.
    var end = anim.shown(app, w).*;
    var saved: [16]options.Slot = undefined;
    if (a.tracks.items.len > saved.len) return null;
    const n = a.tracks.items.len;
    // The slots hold the end colors for `applyOptions`, and then their own values again.
    for (a.tracks.items, 0..) |tr, i| {
        const slot = &w.opts[tr.spec];
        saved[i] = slot.*;
        slot.set = true;
        slot.value = .{ .color = .{ .r = byte(tr.to[0]), .g = byte(tr.to[1]), .b = byte(tr.to[2]), .a = byte(tr.to[3]) } };
    }
    style_mod.applyOptions(w, &end);
    for (a.tracks.items, saved[0..n]) |tr, v| w.opts[tr.spec] = v;
    return .{ .anim = fa, .now = p, .end = end };
}

/// `ztk::clock get` and `ztk::clock set ms`. Only the headless backend can set the clock.
pub fn cmdClock(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs("ztk::clock get|set ?ms?");
    const sub = try it.str(argv[1]);
    if (std.mem.eql(u8, sub, "get") and argv.len == 2) return .{ .int = @divTrunc(app.platform.nowUs(), 1000) };
    if (std.mem.eql(u8, sub, "set") and argv.len == 3) {
        const f = app.platform.vtable.setTimeUs orelse return it.fail("ztk::clock set needs the headless backend", .{});
        const ms = try it.int(argv[2]);
        f(app.platform.ptr, std.math.clamp(ms, 0, 1 << 40) * 1000);
        app.requestFrame();
        return Value.empty;
    }
    return it.wrongArgs("ztk::clock get|set ?ms?");
}
