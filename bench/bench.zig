//! The benchmark of ztk. It runs on the headless backend with the font of
//! the repository, and prints the name of each case, the count of runs,
//! and the median and the 99th percentile in microseconds. The frame
//! cases skip the CPU draw, and `cpu-render-demo` measures it alone.
//! Run it with `zig build bench`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const ztk = @import("ztk");

const gpa = std.heap.smp_allocator;

fn now() i64 {
    return ztk.loop.system_clock.now(null);
}

const World = struct {
    it: ztcl.Interp,
    head: *ztk.headless.Headless,
    app: *ztk.App,

    fn init(w: *World, io: std.Io) !void {
        try w.it.init(gpa);
        w.head = try ztk.headless.Headless.init(gpa);
        w.app = try ztk.App.init(gpa, &w.it, .{ .platform = w.head.platform(), .io = io, .animations = false });
    }

    fn deinit(w: *World) void {
        w.app.deinit();
        w.head.deinit();
        w.it.deinit();
    }

    fn eval(w: *World, text: []const u8) void {
        _ = w.it.eval(text) catch {
            std.debug.print("bench: script error: {s}\n", .{w.it.str(w.it.result) catch "?"});
            std.process.exit(1);
        };
    }
};

const thousand =
    "for {set i 0} {$i < 1000} {incr i} {" ++
    " if {$i % 2} { label .w$i -text w$i -width 4 } else { button .w$i -text b$i -width 4 };" ++
    " grid .w$i -row [expr {$i / 40}] -column [expr {$i % 40}] }; update";

fn report(name: []const u8, samples: []i64) void {
    std.mem.sort(i64, samples, {}, std.sort.asc(i64));
    const n = samples.len;
    const med = samples[n / 2];
    const p99 = samples[@min((n * 99) / 100, n - 1)];
    std.debug.print("{s:<18} runs {d:<6} median {d:>10.3} us  p99 {d:>10.3} us\n", .{ name, n, @as(f64, @floatFromInt(med)) / 1000.0, @as(f64, @floatFromInt(p99)) / 1000.0 });
}

/// Times in nanoseconds are kept in the samples so that the idle case has a fraction of a microsecond.
fn nowNs() i64 {
    return now() * 1000;
}

/// The median, the 99th percentile, and the largest sample, in ms.
fn stat3(samples: []i64) [3]f64 {
    std.mem.sort(i64, samples, {}, std.sort.asc(i64));
    const n = samples.len;
    const ms = struct {
        fn f(v: i64) f64 {
            return @as(f64, @floatFromInt(v)) / 1e6;
        }
    }.f;
    return .{ ms(samples[n / 2]), ms(samples[@min((n * 99) / 100, n - 1)]), ms(samples[n - 1]) };
}

const flex_tcl = @embedFile("flex-resize.tcl");

/// flex-resize-N and grid-resize-N: the window of bench/flex-resize.tcl
/// gets a new size for each of 300 frames. It prints the layout time and
/// the frame time of each frame (the frame skips the CPU draw).
fn flexResize(io: std.Io, mode: []const u8, n: u32) !void {
    var w: World = undefined;
    try w.init(io);
    defer w.deinit();
    w.head.skip_draw = true;
    w.eval(flex_tcl);
    var cmd: [96]u8 = undefined;
    w.eval(try std.fmt.bufPrint(&cmd, "set ::count [flexBench {s} {d}]; wm geometry . 1000x700; update", .{ mode, n }));
    const cv = w.it.eval("set ::count") catch unreachable;
    const widgets = std.fmt.parseInt(u32, w.it.str(cv) catch "0", 10) catch 0;
    const runs = 300;
    var lay: [runs]i64 = undefined;
    var tot: [runs]i64 = undefined;
    const st = &w.app.stats;
    const li = @backingInt(ztk.stats.Stage.layout);
    for (0..runs) |i| {
        const text = try std.fmt.bufPrint(&cmd, "wm geometry . {d}x{d}; update", .{ 900 + (i % 60) * 5, 650 + (i % 40) * 4 });
        const c0 = st.counts[li];
        const t0 = nowNs();
        w.eval(text);
        tot[i] = nowNs() - t0;
        var sum: i64 = 0;
        var k = c0;
        while (k < st.counts[li]) : (k += 1) sum += st.samples[li][@intCast(k % 4096)];
        lay[i] = sum * 1000;
    }
    const l = stat3(&lay);
    const f = stat3(&tot);
    std.debug.print("{s}-resize-{d:<5} widgets {d:<5} layout ms p50 {d:.3} p99 {d:.3} max {d:.3}  frame ms p50 {d:.3} p99 {d:.3} max {d:.3}\n", .{ mode, n, widgets, l[0], l[1], l[2], f[0], f[1], f[2] });
}

/// An allocator that counts the bytes in use, for the bytes of an item.
const Counting = struct {
    child: std.mem.Allocator,
    live: std.atomic.Value(usize) = .init(0),

    fn allocator(c: *Counting) std.mem.Allocator {
        return .{ .ptr = c, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }
    fn alloc(ctx: *anyopaque, n: usize, a: std.mem.Alignment, ra: usize) ?[*]u8 {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        const p = c.child.rawAlloc(n, a, ra) orelse return null;
        _ = c.live.fetchAdd(n, .monotonic);
        return p;
    }
    fn resize(ctx: *anyopaque, m: []u8, a: std.mem.Alignment, n: usize, ra: usize) bool {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        if (!c.child.rawResize(m, a, n, ra)) return false;
        _ = c.live.fetchAdd(n, .monotonic);
        _ = c.live.fetchSub(m.len, .monotonic);
        return true;
    }
    fn remap(ctx: *anyopaque, m: []u8, a: std.mem.Alignment, n: usize, ra: usize) ?[*]u8 {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        const p = c.child.rawRemap(m, a, n, ra) orelse return null;
        _ = c.live.fetchAdd(n, .monotonic);
        _ = c.live.fetchSub(m.len, .monotonic);
        return p;
    }
    fn free(ctx: *anyopaque, m: []u8, a: std.mem.Alignment, ra: usize) void {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        c.child.rawFree(m, a, ra);
        _ = c.live.fetchSub(m.len, .monotonic);
    }
};

/// canvas-scale-N: a canvas with N rectangles on a grid of 1 000 columns,
/// 10 points apart, over a scroll region that holds them all. It times
/// the create of the N items and the first frame, and then a pan
/// (`xview moveto`), a zoom by `scale all`, a change of the fill of one
/// item, and a hit test (`find closest` and `find overlapping`), each with
/// the frame after it. It also gives the bytes in use for each item.
fn canvasScale(io: std.Io, n: u32) !void {
    var counter: Counting = .{ .child = gpa };
    const ca = counter.allocator();
    var w: World = undefined;
    try w.it.init(ca);
    w.head = try ztk.headless.Headless.init(ca);
    w.app = try ztk.App.init(ca, &w.it, .{ .platform = w.head.platform(), .io = io, .animations = false });
    defer w.deinit();
    w.head.skip_draw = true;
    const side = 10 * @as(u64, @min(n, 1000));
    const rows = (n + 999) / 1000;
    var cmd: [256]u8 = undefined;
    w.eval(try std.fmt.bufPrint(&cmd, "canvas .c -width 800 -height 600 -scrollregion {{0 0 {d} {d}}}; pack .c; update", .{ side, 10 * rows }));
    w.eval("proc fill {n} { for {set i 0} {$i < $n} {incr i} { set x [expr {($i % 1000) * 10}]; set y [expr {($i / 1000) * 10}];" ++
        " .c create rectangle $x $y [expr {$x + 8}] [expr {$y + 8}] -fill #4080c0 -outline {} } }");
    const before = counter.live.load(.monotonic);
    const t0 = nowNs();
    w.eval(try std.fmt.bufPrint(&cmd, "fill {d}; update", .{n}));
    const create_ms = @as(f64, @floatFromInt(nowNs() - t0)) / 1e6;
    const bytes = (counter.live.load(.monotonic) -| before) / n;
    std.debug.print("canvas-scale-{d:<8} create+frame ms {d:.1}  bytes/item {d}\n", .{ n, create_ms, bytes });

    const mid = n / 2 + 1;
    const Case = struct { name: []const u8, runs: usize };
    const cases = [_]Case{ .{ .name = "pan", .runs = 40 }, .{ .name = "zoom", .runs = if (n >= 1_000_000) 6 else 20 }, .{ .name = "change", .runs = 40 }, .{ .name = "closest", .runs = if (n >= 1_000_000) 10 else 40 }, .{ .name = "overlapping", .runs = 40 } };
    var s: [40]i64 = undefined;
    for (cases) |c| {
        for (s[0..c.runs], 0..) |*slot, i| {
            const x = (i * 97) % @max(side, 1);
            const y = (i * 31) % (10 * rows);
            const text = if (std.mem.eql(u8, c.name, "pan"))
                try std.fmt.bufPrint(&cmd, ".c xview moveto {d:.3}; .c yview moveto {d:.3}; update", .{ @as(f64, @floatFromInt(i % 20)) / 20.0, @as(f64, @floatFromInt(i % 7)) / 7.0 })
            else if (std.mem.eql(u8, c.name, "zoom"))
                try std.fmt.bufPrint(&cmd, ".c scale all 0 0 {s} {s}; update", .{ if (i % 2 == 0) "1.25" else "0.8", if (i % 2 == 0) "1.25" else "0.8" })
            else if (std.mem.eql(u8, c.name, "change"))
                try std.fmt.bufPrint(&cmd, ".c itemconfigure {d} -fill {s}; update", .{ mid, if (i % 2 == 0) "#c04040" else "#4080c0" })
            else if (std.mem.eql(u8, c.name, "closest"))
                try std.fmt.bufPrint(&cmd, ".c find closest {d} {d}", .{ x, y })
            else
                try std.fmt.bufPrint(&cmd, ".c find overlapping {d} {d} {d} {d}", .{ x, y, x + 25, y + 25 });
            const t1 = nowNs();
            w.eval(text);
            slot.* = nowNs() - t1;
        }
        const st = stat3(s[0..c.runs]);
        std.debug.print("canvas-scale-{d:<8} {s:<12} ms p50 {d:.3} p99 {d:.3} max {d:.3}\n", .{ n, c.name, st[0], st[1], st[2] });
    }
}

/// touch-scroll-300: the scene of #1298. A canvas window item holds a flex
/// column of 300 rows of two labels and a button, in a window of the size
/// of the Raspberry Pi Touch Display 2 (720 by 1280). A finger pans the
/// canvas by 6 pixels in each frame, down and up, with transitions on. The
/// time is the frame of each move.
fn touchScroll(io: std.Io, buf: *[400]i64) !void {
    var ts: World = undefined;
    try ts.it.init(gpa);
    ts.head = try ztk.headless.Headless.init(gpa);
    ts.app = try ztk.App.init(gpa, &ts.it, .{ .platform = ts.head.platform(), .io = io, .animations = true });
    defer ts.deinit();
    ts.head.skip_draw = true;
    ts.eval(
        \\wm geometry . 720x1280
        \\canvas .c -yscrollincrement 1 -highlightthickness 0
        \\pack .c -fill both -expand 1
        \\frame .c.f
        \\ztk::style add {Frame.col { display: flex; flex-direction: column; } Frame.row { display: flex; gap: 8px; padding: 6px; }}
        \\ztk::class .c.f add col
        \\for {set i 0} {$i < 300} {incr i} {
        \\    frame .c.f.r$i; ztk::class .c.f.r$i add row
        \\    label .c.f.r$i.a -text "Row $i"; label .c.f.r$i.b -text "Some detail text for row $i"; button .c.f.r$i.c -text Open
        \\}
        \\update
        \\.c create window 0 0 -window .c.f -anchor nw -width 720
        \\update
        \\.c configure -scrollregion [.c bbox all]
        \\update
    );
    const win = ts.app.window.?;
    var y: f32 = 1100;
    ts.head.touch(win, 0, .began, 360, y);
    ts.eval("update");
    const runs = 400;
    for (buf[0..runs], 0..) |*slot, i| {
        ts.head.advance(16);
        y += if ((i / 100) % 2 == 0) -6 else 6;
        ts.head.touch(win, 0, .moved, 360, y);
        const t0 = nowNs();
        ts.eval("update");
        slot.* = nowNs() - t0;
    }
    ts.head.touch(win, 0, .ended, 360, y);
    ts.eval("update");
    report("touch-scroll-300", buf[0..runs]);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var buf: [400]i64 = undefined;

    // `zig build bench -- flex` runs only the resize cases of flex and grid.
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const only_flex = args.len > 1 and std.mem.eql(u8, args[1], "flex");
    // `zig build bench -- canvas` runs only canvas-scale, with 1 000 000
    // items too; the full run has 10 000 and 100 000.
    // `zig build bench -- touch` runs only touch-scroll-300, the scene of a
    // finger scroll on a Raspberry Pi panel (#1298).
    if (args.len > 1 and std.mem.eql(u8, args[1], "touch")) return touchScroll(io, &buf);
    if (args.len > 1 and std.mem.eql(u8, args[1], "canvas")) {
        for ([_]u32{ 10_000, 100_000, 1_000_000 }) |n| try canvasScale(io, n);
        return;
    }
    for ([_]u32{ 100, 1000, 5000 }) |n| {
        try flexResize(io, "flex", n);
        try flexResize(io, "grid", n);
    }
    if (only_flex) return;
    for ([_]u32{ 10_000, 100_000 }) |n| try canvasScale(io, n);

    // build-1000: the script makes 1 000 widgets and the first frame draws.
    {
        var s: [20]i64 = undefined;
        for (&s) |*slot| {
            var w: World = undefined;
            try w.init(io);
            w.head.skip_draw = true;
            const t0 = nowNs();
            w.eval(thousand);
            slot.* = nowNs() - t0;
            w.deinit();
        }
        report("build-1000", &s);
    }

    // pack-resize-1000: 1 000 packed labels in 25 rows, and one resize of `.` for each frame.
    {
        var pw: World = undefined;
        try pw.init(io);
        defer pw.deinit();
        pw.head.skip_draw = true;
        pw.eval("for {set r 0} {$r < 25} {incr r} { frame .r$r; pack .r$r -fill x -expand 1;" ++
            " for {set c 0} {$c < 40} {incr c} { label .r$r.l$c -text $c; pack .r$r.l$c -side left -fill both -expand 1 } }; update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            var cmd: [64]u8 = undefined;
            const text = try std.fmt.bufPrint(&cmd, "wm geometry . {d}x{d}; update", .{ 1200 + (i % 50) * 4, 700 + (i % 30) * 3 });
            const t0 = nowNs();
            pw.eval(text);
            slot.* = nowNs() - t0;
        }
        report("pack-resize-1000", buf[0..runs]);
    }

    var w: World = undefined;
    try w.init(io);
    defer w.deinit();
    w.head.skip_draw = true;
    w.eval(thousand);

    // frame-full-1000: a new sheet restyles all widgets, so the layout and the paint run too.
    {
        const runs = 40;
        for (buf[0..runs], 0..) |*slot, i| {
            var cmd: [160]u8 = undefined;
            const text = try std.fmt.bufPrint(&cmd, "ztk::style add {{:root {{ --bg: #{x:0>2}{x:0>2}{x:0>2}; --field-bg: #{x:0>2}8080; --fg: #101010 }}}}; update", .{ 0x40 + i, 0x50 + i, 0x60 + i, 0x70 + i });
            const t0 = nowNs();
            w.eval(text);
            slot.* = nowNs() - t0;
        }
        report("frame-full-1000", buf[0..runs]);
    }

    // frame-hover-1000: the pointer moves from one button to the next.
    {
        const runs = 200;
        const a = w.app.find(".w0").?;
        const b = w.app.find(".w2").?;
        w.eval("update");
        for (buf[0..runs], 0..) |*slot, i| {
            const target = if (i % 2 == 0) b else a;
            const t0 = nowNs();
            w.head.pointerMove(w.app.window.?, @floatFromInt(target.geom.x + 2), @floatFromInt(target.geom.y + 2));
            w.eval("update");
            slot.* = nowNs() - t0;
        }
        report("frame-hover-1000", buf[0..runs]);
    }

    // frame-text-1000: the text of one label changes with the same size.
    {
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            const t0 = nowNs();
            w.eval(if (i % 2 == 0) ".w1 configure -text aaaa; update" else ".w1 configure -text bbbb; update");
            slot.* = nowNs() - t0;
        }
        report("frame-text-1000", buf[0..runs]);
    }

    // anim-hover-1000 and anim-1000 run on their own App with transitions on and a manual clock.
    {
        var aw: World = undefined;
        try aw.it.init(gpa);
        aw.head = try ztk.headless.Headless.init(gpa);
        aw.app = try ztk.App.init(gpa, &aw.it, .{ .platform = aw.head.platform(), .io = io, .animations = true });
        defer aw.deinit();
        aw.head.skip_draw = true;
        aw.eval("ztk::style add {Button { transition: background-color 200ms ease } Button:hover { background-color: #ff0000 }}");
        aw.eval(thousand);
        // anim-hover-1000: the pointer moves to the next button, and the frames of the transition follow.
        const runs = 200;
        const a = aw.app.find(".w0").?;
        const b2 = aw.app.find(".w2").?;
        for (buf[0..runs], 0..) |*slot, i| {
            if (i % 10 == 0) {
                const tg = if ((i / 10) % 2 == 0) b2 else a;
                aw.head.pointerMove(aw.app.window.?, @floatFromInt(tg.geom.x + 2), @floatFromInt(tg.geom.y + 2));
            }
            aw.head.advance(16);
            const t0 = nowNs();
            aw.eval("update");
            slot.* = nowNs() - t0;
        }
        report("anim-hover-1000", buf[0..runs]);
        // anim-1000: 1 000 option animations of ztk::animate run at once.
        aw.eval("for {set i 0} {$i < 1000} {incr i} { ztk::animate .w$i -background #00ff00 -duration 5000 -easing linear }");
        for (buf[0..runs]) |*slot| {
            aw.head.advance(16);
            const t0 = nowNs();
            aw.eval("update");
            slot.* = nowNs() - t0;
        }
        report("anim-1000", buf[0..runs]);
        // anim-held-1000: the render thread draws the last frame again with 1 000 animations moved, with no UI work.
        if (aw.app.render.last) |f| {
            for (buf[0..runs], 0..) |*slot, i| {
                const t0 = nowNs();
                std.mem.doNotOptimizeAway(ztk.scene.applyAnims(f, f.time_us + @as(i64, @intCast(i)) * 1000));
                slot.* = nowNs() - t0;
            }
            report("anim-held-1000", buf[0..runs]);
        }
    }

    // check-toggle-1000: 1 000 checkbuttons, one toggles and its indicator moves for each frame.
    {
        var cw: World = undefined;
        try cw.it.init(gpa);
        cw.head = try ztk.headless.Headless.init(gpa);
        cw.app = try ztk.App.init(gpa, &cw.it, .{ .platform = cw.head.platform(), .io = io, .animations = true });
        defer cw.deinit();
        cw.head.skip_draw = true;
        cw.eval("for {set i 0} {$i < 1000} {incr i} { checkbutton .c$i -text c$i; grid .c$i -row [expr {$i / 25}] -column [expr {$i % 25}] }; update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            var cmd: [48]u8 = undefined;
            const text = try std.fmt.bufPrint(&cmd, ".c{d} toggle; update", .{(i / 10) % 1000});
            cw.head.advance(16);
            const t0 = nowNs();
            cw.eval(if (i % 10 == 0) text else "update");
            slot.* = nowNs() - t0;
        }
        report("check-toggle-1000", buf[0..runs]);
    }

    // toplevel-open: a new toplevel with 50 widgets, to its first frame.
    {
        const runs = 50;
        for (buf[0..runs], 0..) |*slot, i| {
            var cmd: [200]u8 = undefined;
            const text = try std.fmt.bufPrint(&cmd, "toplevel .t{d}; for {{set k 0}} {{$k < 50}} {{incr k}} {{ label .t{d}.l$k -text l$k; grid .t{d}.l$k -row [expr {{$k / 5}}] -column [expr {{$k % 5}}] }}; update", .{ i, i, i });
            const t0 = nowNs();
            w.eval(text);
            slot.* = nowNs() - t0;
            var del: [32]u8 = undefined;
            w.eval(try std.fmt.bufPrint(&del, "destroy .t{d}", .{i}));
        }
        report("toplevel-open", buf[0..runs]);
    }

    // scale-drag: the pointer drags the slider of a scale beside 1 000 widgets, one motion for each frame.
    {
        w.eval("scale .sd -orient horizontal -from 0 -to 1000 -length 400; grid .sd -row 100 -column 0 -columnspan 20; update");
        const sd = w.app.find(".sd").?;
        w.eval(".sd set 0; update");
        const r = try w.it.str(try w.it.eval(".sd coords"));
        var parts = std.mem.splitScalar(u8, r, ' ');
        const cx = try std.fmt.parseFloat(f32, parts.next().?) + @as(f32, @floatFromInt(sd.geom.x));
        const cy = try std.fmt.parseFloat(f32, parts.next().?) + @as(f32, @floatFromInt(sd.geom.y));
        const win = w.app.window.?;
        w.head.pointerMove(win, cx, cy);
        w.head.pointerButton(win, 1, true);
        w.eval("update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            w.head.pointerMove(win, cx + @as(f32, @floatFromInt(i % 300)), cy);
            const t0 = nowNs();
            w.eval("update");
            slot.* = nowNs() - t0;
        }
        w.head.pointerButton(win, 1, false);
        w.eval("update; destroy .sd; update");
        report("scale-drag", buf[0..runs]);
    }

    // progress-indeterminate: an indeterminate progress bar runs `start` beside 1 000 widgets,
    // with transitions on. The render thread moves the bar, and the UI thread runs the step timer.
    // combobox-open: the list of a combobox beside 1 000 widgets opens, one open for each frame.
    {
        var pw: World = undefined;
        try pw.it.init(gpa);
        pw.head = try ztk.headless.Headless.init(gpa);
        pw.app = try ztk.App.init(gpa, &pw.it, .{ .platform = pw.head.platform(), .io = io, .animations = true });
        defer pw.deinit();
        pw.head.skip_draw = true;
        pw.eval(thousand);
        pw.eval("ttk::progressbar .pi -mode indeterminate -length 300; grid .pi -row 101 -column 0 -columnspan 20; update; .pi start");
        const runs = 200;
        for (buf[0..runs]) |*slot| {
            pw.head.advance(16);
            const t0 = nowNs();
            pw.eval("update");
            slot.* = nowNs() - t0;
        }
        pw.eval(".pi stop; destroy .pi; update");
        report("progress-indeterminate", buf[0..runs]);
        pw.eval("set v {}; for {set i 0} {$i < 40} {incr i} {lappend v \"Item $i\"}; ttk::combobox .cbx -values $v; grid .cbx -row 101 -column 0 -columnspan 20; focus .cbx; update");
        for (buf[0..runs]) |*slot| {
            pw.head.advance(16);
            const t0 = nowNs();
            pw.eval("event generate .cbx <Key-Down>; update");
            slot.* = nowNs() - t0;
            pw.eval("event generate .cbx <Key-Escape>");
            pw.head.advance(400);
            pw.eval("update");
        }
        report("combobox-open", buf[0..runs]);
    }

    // scroll-wheel: fine wheel steps (a touchpad) scroll an entry and its scrollbar beside 1 000 widgets,
    // one step for each frame, on an App with transitions on, so the view eases and glides.
    {
        var sw: World = undefined;
        try sw.it.init(gpa);
        sw.head = try ztk.headless.Headless.init(gpa);
        sw.app = try ztk.App.init(gpa, &sw.it, .{ .platform = sw.head.platform(), .io = io, .animations = true });
        defer sw.deinit();
        sw.head.skip_draw = true;
        sw.eval(thousand);
        sw.eval("entry .we -width 30 -xscrollcommand {.ws set}; scrollbar .ws -orient horizontal -command {.we xview}; .we insert 0 [string repeat {scroll the long text } 200]; .we icursor 0; grid .we -row 101 -column 0 -columnspan 20; grid .ws -row 102 -column 0 -columnspan 20 -sticky ew; update");
        const we = sw.app.find(".we").?;
        const win = sw.app.window.?;
        sw.head.pointerMove(win, @floatFromInt(we.geom.x + 20), @floatFromInt(we.geom.y + 5));
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            sw.head.advance(16);
            sw.head.pointerScroll(win, if ((i / 50) % 2 == 0) 0.3 else -0.3, 0);
            const t0 = nowNs();
            sw.eval("update");
            slot.* = nowNs() - t0;
        }
        report("scroll-wheel", buf[0..runs]);
    }

    try touchScroll(io, &buf);

    // menu-open: a press posts a menu of 20 entries beside 1,000 widgets, with
    // transitions on, so the frame has the open move. The time is the post and its frame.
    {
        var mw: World = undefined;
        try mw.it.init(gpa);
        mw.head = try ztk.headless.Headless.init(gpa);
        mw.app = try ztk.App.init(gpa, &mw.it, .{ .platform = mw.head.platform(), .io = io, .animations = true });
        defer mw.deinit();
        mw.head.skip_draw = true;
        mw.eval(thousand);
        mw.eval("menu .m -tearoff 0; for {set i 0} {$i < 20} {incr i} {.m add command -label \"Entry $i\" -accelerator Ctrl+$i}; update");
        const runs = 200;
        for (buf[0..runs]) |*slot| {
            mw.head.advance(16);
            const t0 = nowNs();
            mw.eval("tk_popup .m 40 40; update");
            slot.* = nowNs() - t0;
            mw.head.advance(16);
            mw.eval(".m unpost; update");
        }
        report("menu-open", buf[0..runs]);
    }

    // sash-drag: the pointer drags the sash of a panedwindow with 500 widgets
    // in each pane, one motion for each frame, with transitions on. Each motion
    // changes the sizes of the two panes, so each frame has their layout.
    {
        var pw: World = undefined;
        try pw.it.init(gpa);
        pw.head = try ztk.headless.Headless.init(gpa);
        pw.app = try ztk.App.init(gpa, &pw.it, .{ .platform = pw.head.platform(), .io = io, .animations = true });
        defer pw.deinit();
        pw.head.skip_draw = true;
        pw.eval("panedwindow .p; foreach n {a b} { frame .p.$n; for {set i 0} {$i < 500} {incr i} { label .p.$n.l$i -text $n$i; grid .p.$n.l$i -row [expr {$i / 20}] -column [expr {$i % 20}] } }; .p add .p.a .p.b -stretch always; pack .p -fill both -expand 1; wm geometry . 1600x900; update");
        const p = pw.app.find(".p").?;
        const win = pw.app.window.?;
        const sv = try pw.it.eval("lindex [.p sash coord 0] 0");
        const sx: f32 = @floatFromInt(p.geom.x + @as(i32, @intCast(try pw.it.int(sv))) + 1);
        const sy: f32 = @floatFromInt(p.geom.y + 200);
        pw.head.pointerMove(win, sx, sy);
        pw.head.pointerButton(win, 1, true);
        pw.eval("update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            pw.head.advance(16);
            const k: f32 = @floatFromInt(i % 100);
            pw.head.pointerMove(win, sx + (if ((i / 100) % 2 == 0) k else 100 - k) * 3, sy);
            const t0 = nowNs();
            pw.eval("update");
            slot.* = nowNs() - t0;
        }
        pw.head.pointerButton(win, 1, false);
        report("sash-drag", buf[0..runs]);
    }

    // tab-change: a notebook of 3 tabs with 300 labels on each page changes
    // its tab each 10 frames, with transitions on, so most frames have the
    // slide of the indicator and the fade of the page.
    {
        var nw: World = undefined;
        try nw.it.init(gpa);
        nw.head = try ztk.headless.Headless.init(gpa);
        nw.app = try ztk.App.init(gpa, &nw.it, .{ .platform = nw.head.platform(), .io = io, .animations = true });
        defer nw.deinit();
        nw.head.skip_draw = true;
        nw.eval("ttk::notebook .n; foreach n {a b c} { ttk::frame .n.$n; for {set i 0} {$i < 300} {incr i} { label .n.$n.l$i -text $n$i; grid .n.$n.l$i -row [expr {$i / 15}] -column [expr {$i % 15}] }; .n add .n.$n -text \"Page $n\" }; pack .n -fill both -expand 1; update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            nw.head.advance(16);
            if (i % 10 == 0) {
                var sbuf: [32]u8 = undefined;
                nw.eval(std.fmt.bufPrint(&sbuf, ".n select {d}", .{(i / 10) % 3}) catch unreachable);
            }
            const t0 = nowNs();
            nw.eval("update");
            slot.* = nowNs() - t0;
        }
        report("tab-change", buf[0..runs]);
    }

    // listbox-scroll-10000: fine wheel steps scroll a listbox of 10,000 rows, one step
    // for each frame, with transitions on, and a press selects a row each 20 frames.
    {
        var lw: World = undefined;
        try lw.it.init(gpa);
        lw.head = try ztk.headless.Headless.init(gpa);
        lw.app = try ztk.App.init(gpa, &lw.it, .{ .platform = lw.head.platform(), .io = io, .animations = true });
        defer lw.deinit();
        lw.head.skip_draw = true;
        lw.eval("listbox .lb -height 20; for {set i 0} {$i < 10000} {incr i} {.lb insert end \"Row $i of the list\"}; pack .lb; update");
        const lb = lw.app.find(".lb").?;
        const win = lw.app.window.?;
        lw.head.pointerMove(win, @floatFromInt(lb.geom.x + 30), @floatFromInt(lb.geom.y + 40));
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            lw.head.advance(16);
            lw.head.pointerScroll(win, 0, if ((i / 100) % 2 == 0) 0.4 else -0.4);
            if (i % 20 == 10) lw.head.click(win, @floatFromInt(lb.geom.x + 30), @floatFromInt(lb.geom.y + 40));
            const t0 = nowNs();
            lw.eval("update");
            slot.* = nowNs() - t0;
        }
        report("listbox-scroll-10000", buf[0..runs]);
    }

    // canvas-10000-scroll: a canvas with 10 000 items (a grid of 5 000 cells, each a rectangle
    // and a text) scrolls by fine wheel steps, one step for each frame, with transitions on.
    // canvas-drag: the pointer drags one item of the same canvas, one motion for each frame.
    {
        var cv: World = undefined;
        try cv.it.init(gpa);
        cv.head = try ztk.headless.Headless.init(gpa);
        cv.app = try ztk.App.init(gpa, &cv.it, .{ .platform = cv.head.platform(), .io = io, .animations = true });
        defer cv.deinit();
        cv.head.skip_draw = true;
        cv.eval(
            \\canvas .c -width 800 -height 600 -scrollregion {0 0 5000 2400} -highlightthickness 0
            \\pack .c
            \\for {set r 0} {$r < 100} {incr r} {
            \\  for {set k 0} {$k < 50} {incr k} {
            \\    set x [expr {$k * 100}]; set y [expr {$r * 24}]
            \\    .c create rectangle $x $y [expr {$x + 100}] [expr {$y + 24}] -fill #ffffff -outline #d0d0d0
            \\    .c create text [expr {$x + 6}] [expr {$y + 12}] -text "R$r C$k" -anchor w
            \\  }
            \\}
            \\.c create oval 40 40 80 80 -fill #2563eb -tags drag
            \\.c bind drag <Button-1> {set ::px %x; set ::py %y}
            \\.c bind drag <B1-Motion> {.c move current [expr {%x - $::px}] [expr {%y - $::py}]; set ::px %x; set ::py %y}
            \\update
        );
        const win = cv.app.window.?;
        cv.head.pointerMove(win, 400, 300);
        cv.eval("update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            cv.head.advance(16);
            cv.head.pointerScroll(win, 0, if ((i / 50) % 2 == 0) 0.4 else -0.4);
            const t0 = nowNs();
            cv.eval("update");
            slot.* = nowNs() - t0;
        }
        report("canvas-10000-scroll", buf[0..runs]);
        cv.eval(".c xview moveto 0; .c yview moveto 0; update");
        cv.head.advance(500);
        cv.eval("update");
        cv.head.pointerMove(win, 60, 60);
        cv.head.pointerButton(win, 1, true);
        cv.eval("update");
        for (buf[0..runs], 0..) |*slot, i| {
            cv.head.advance(16);
            cv.head.pointerMove(win, 60 + @as(f32, @floatFromInt(i % 300)), 60 + @as(f32, @floatFromInt(i % 100)));
            const t0 = nowNs();
            cv.eval("update");
            slot.* = nowNs() - t0;
        }
        cv.head.pointerButton(win, 1, false);
        report("canvas-drag", buf[0..runs]);
    }

    // text-1mb-scroll: a text widget with 1 MB of text (16,384 lines of 64 bytes, with
    // -wrap word) scrolls by wheel steps from its middle, one step for each frame.
    // text-1mb-type: a key in the middle of the same buffer.
    {
        var tx: World = undefined;
        try tx.it.init(gpa);
        tx.head = try ztk.headless.Headless.init(gpa);
        tx.app = try ztk.App.init(gpa, &tx.it, .{ .platform = tx.head.platform(), .io = io, .animations = true });
        defer tx.deinit();
        tx.head.skip_draw = true;
        tx.eval(
            \\text .t -width 100 -height 40 -wrap word
            \\pack .t -fill both -expand 1
            \\.t insert end [string repeat "abcdefg hijklmn opqrstu vwxyz01 2345678 9ABCDEF GHIJKLM NOPQRS\n" 16384]
            \\.t yview moveto 0.5
            \\update
        );
        const win = tx.app.window.?;
        tx.head.pointerMove(win, 300, 300);
        tx.eval("update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            tx.head.advance(16);
            tx.head.pointerScroll(win, 0, if ((i / 100) % 2 == 0) 3 else -3);
            const t0 = nowNs();
            tx.eval("update");
            slot.* = nowNs() - t0;
        }
        report("text-1mb-scroll", buf[0..runs]);
        // text-1mb-type: one key in the middle of the same buffer, through
        // the class bindings, with the caret in the window.
        tx.eval("focus .t; .t mark set insert 8192.10; .t see insert; update");
        for (buf[0..runs]) |*slot| {
            tx.head.advance(16);
            const t0 = nowNs();
            try tx.head.typeText(win, "a");
            tx.eval("update");
            slot.* = nowNs() - t0;
        }
        report("text-1mb-type", buf[0..runs]);
    }

    // treeview-10000-scroll: a ttk::treeview with 10,000 rows in 100 open
    // folders and two columns scrolls by wheel steps, one step for each frame.
    // treeview-open: a folder of 100 rows in the window opens and closes,
    // and each frame of the move of the rows is measured.
    {
        var tv: World = undefined;
        try tv.it.init(gpa);
        tv.head = try ztk.headless.Headless.init(gpa);
        tv.app = try ztk.App.init(gpa, &tv.it, .{ .platform = tv.head.platform(), .io = io, .animations = true });
        defer tv.deinit();
        tv.head.skip_draw = true;
        tv.eval(
            \\ttk::treeview .t -columns {size date} -height 30
            \\pack .t -fill both -expand 1
            \\for {set f 0} {$f < 100} {incr f} {
            \\  .t insert {} end -id f$f -text "Folder $f" -open 1
            \\  for {set i 0} {$i < 99} {incr i} { .t insert f$f end -text "File $i" -values [list [expr {$i * 7}] 2026-11-26] }
            \\}
            \\.t yview moveto 0.5
            \\update
        );
        const win = tv.app.window.?;
        tv.head.pointerMove(win, 100, 100);
        tv.eval("update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            tv.head.advance(16);
            tv.head.pointerScroll(win, 0, if ((i / 100) % 2 == 0) 3 else -3);
            const t0 = nowNs();
            tv.eval("update");
            slot.* = nowNs() - t0;
        }
        report("treeview-10000-scroll", buf[0..runs]);
        tv.eval(".t see f50; .t yview moveto [lindex [.t yview] 0]; update");
        for (buf[0..runs], 0..) |*slot, i| {
            if (i % 20 == 0) tv.eval(if ((i / 20) % 2 == 0) ".t item f50 -open 0" else ".t item f50 -open 1");
            tv.head.advance(16);
            const t0 = nowNs();
            tv.eval("update");
            slot.* = nowNs() - t0;
        }
        report("treeview-open", buf[0..runs]);
    }
    // treeview-2000-live (#925): a table of 2,000 processes in a ttk::treeview
    // of 10 columns at 1280 x 800, sorted by CPU, as a system monitor shows
    // it. Each 60 frames (one second at 16 ms), each row gets new values,
    // and the rows are sorted and moved again: about 60 rows are in view,
    // and the rest are hidden. The time of a frame is the script of the
    // change and the update after it. The budget is a p99 under 16.7 ms on
    // a ReleaseFast build. The CPU draw is skipped, as in the other cases.
    {
        var tv: World = undefined;
        try tv.init(io);
        defer tv.deinit();
        tv.head.skip_draw = true;
        tv.eval(
            \\wm geometry . 1280x800
            \\set cols {pid user cpu mem rss threads state started time command}
            \\ttk::treeview .t -columns $cols -show headings
            \\foreach c $cols { .t heading $c -text $c; .t column $c -width 120 }
            \\pack .t -fill both -expand 1
            \\set ::seed 1
            \\proc rnd {n} { set ::seed [expr {($::seed * 1103515245 + 12345) % 2147483648}]; expr {($::seed >> 8) % $n} }
            \\proc row {i} {
            \\  list [expr {1000 + $i}] user[expr {$i % 7}] [expr {[rnd 1000] / 10.0}] [expr {[rnd 500] / 10.0}] [rnd 900000] [rnd 64] S 10:[format %02d [expr {$i % 60}]] [rnd 99999] /usr/bin/proc$i
            \\}
            \\for {set i 0} {$i < 2000} {incr i} { .t insert {} end -id p$i -values [row $i] }
            \\proc resort {} {
            \\  set k 0
            \\  foreach r [lsort -real -decreasing -index 1 [lmap id [.t children {}] {list $id [.t set $id cpu]}]] {
            \\    .t move [lindex $r 0] {} $k
            \\    incr k
            \\  }
            \\}
            \\proc tick {} {
            \\  for {set i 0} {$i < 2000} {incr i} { .t item p$i -values [row $i] }
            \\  resort
            \\}
            \\resort
            \\update
        );
        const runs = 360;
        var change_buf: [6]i64 = undefined;
        var changes: usize = 0;
        for (buf[0..runs], 0..) |*slot, i| {
            tv.head.advance(16);
            const t0 = nowNs();
            if (i % 60 == 0) {
                tv.eval("tick");
                change_buf[changes] = nowNs() - t0;
                changes += 1;
            }
            tv.eval("update");
            slot.* = nowNs() - t0;
        }
        const f = stat3(buf[0..runs]);
        const c = stat3(change_buf[0..changes]);
        std.debug.print("treeview-2000-live frames {d} frame ms p50 {d:.3} p99 {d:.3} max {d:.3}  change script ms p50 {d:.3} max {d:.3}\n", .{ runs, f[0], f[1], f[2], c[0], c[2] });
    }
    // dialog-open: a message box opens over the window and fades in. Each
    // frame of the fade is measured, then the box closes, 10 times.
    {
        var dg: World = undefined;
        try dg.it.init(gpa);
        dg.head = try ztk.headless.Headless.init(gpa);
        dg.app = try ztk.App.init(gpa, &dg.it, .{ .platform = dg.head.platform(), .io = io, .animations = true });
        defer dg.deinit();
        dg.head.skip_draw = true;
        dg.eval("label .l -text main; pack .l -padx 100 -pady 80; update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            if (i % 20 == 0) dg.eval("catch {destroy .__tk__messagebox}; ::ztk::dialog::MessageBox . Save warning {Save the changes?} {The changes are lost.} {yes Yes no No cancel Cancel} yes");
            dg.head.advance(16);
            const t0 = nowNs();
            dg.eval("update");
            slot.* = nowNs() - t0;
        }
        report("dialog-open", buf[0..runs]);
    }

    // sheet-10000-scroll: examples/spreadsheet.tcl with 10 000 rows of numbers and a formula in
    // each row scrolls by fine wheel steps, one step for each frame, with transitions on. The
    // grid makes the items of a new block of rows every 16 rows.
    {
        var sh: World = undefined;
        try sh.it.init(gpa);
        sh.head = try ztk.headless.Headless.init(gpa);
        sh.app = try ztk.App.init(gpa, &sh.it, .{ .platform = sh.head.platform(), .io = io, .animations = true, .style_root = "examples" });
        defer sh.deinit();
        sh.head.skip_draw = true;
        const script = try std.Io.Dir.cwd().readFileAlloc(io, "examples/spreadsheet.tcl", gpa, .limited(1 << 20));
        defer gpa.free(script);
        sh.eval(script);
        sh.eval(
            \\for {set r 13} {$r < 10000} {incr r} {
            \\  set n [expr {$r + 1}]
            \\  foreach c {0 1 2 3 4} { ss::put [ss::name $r $c] [expr {($r * 7 + $c * 13) % 500}] 0 }
            \\  ss::put F$n "=sum(B$n:E$n)" 0
            \\}
            \\ss::recalc [array names ss::raw]
            \\ss::render 1
            \\update
        );
        const win = sh.app.window.?;
        sh.head.pointerMove(win, 300, 250);
        sh.eval("update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            sh.head.advance(16);
            sh.head.pointerScroll(win, 0, if ((i / 100) % 2 == 0) 0.6 else -0.6);
            const t0 = nowNs();
            sh.eval("update");
            slot.* = nowNs() - t0;
        }
        report("sheet-10000-scroll", buf[0..runs]);
    }

    // vector-10000-pan: the app of examples/vector with 10 000 more shapes, rectangles and
    // ellipses; a drag of the middle button pans all of them, one motion for each frame.
    // vector-10000-drag: the pointer drags one selected shape of the same drawing, one motion
    // for each frame.
    {
        var vt: World = undefined;
        try vt.it.init(gpa);
        vt.head = try ztk.headless.Headless.init(gpa);
        vt.app = try ztk.App.init(gpa, &vt.it, .{ .platform = vt.head.platform(), .io = io, .animations = true, .style_root = "examples/vector" });
        defer vt.deinit();
        vt.head.skip_draw = true;
        // The files of lib/ in the order of main.tcl, then the start of main.tcl.
        for ([_][]const u8{ "doc", "view", "icons", "tools", "edit", "panel", "files", "keys", "console", "window", "sample" }) |part| {
            var path_buf: [64]u8 = undefined;
            const path = try std.fmt.bufPrint(&path_buf, "examples/vector/lib/{s}.tcl", .{part});
            const script = try std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(1 << 20));
            defer gpa.free(script);
            vt.eval(script);
        }
        vt.eval(
            \\namespace eval vector { variable c .c; variable file "" }
            \\ztk::style load vector.css
            \\vector::keys::create
            \\vector::window::create
            \\vector::tools::attach .c
            \\vector::files::create
            \\vector::keys::menus
            \\vector::sample::draw .c
            \\wm geometry . 960x680
            \\update
            \\vector::view::fit .c
            \\set style [vector::panel::style]
            \\for {set i 0} {$i < 10000} {incr i} {
            \\  set x [expr {($i % 100) * 6}]; set y [expr {($i / 100) * 4}]
            \\  if {$i % 2} { vector::doc::add .c rect [list $x $y [expr {$x + 5}] [expr {$y + 3}]] $style } else { vector::doc::add .c ellipse [list $x $y [expr {$x + 4}] [expr {$y + 4}]] $style }
            \\}
            \\set id [vector::doc::add .c rect {300 200 360 250} [dict replace $style fill #ef4444]]
            \\ztk::canvas selection .c set [list $id]
            \\focus .c
            \\update
        );
        const win = vt.app.window.?;
        const c = vt.app.find(".c").?;
        const cx: f32 = @floatFromInt(c.geom.x);
        const cy: f32 = @floatFromInt(c.geom.y);
        vt.head.pointerMove(win, cx + 100, cy + 100);
        vt.head.pointerButton(win, 2, true);
        vt.eval("update");
        const runs = 200;
        for (buf[0..runs], 0..) |*slot, i| {
            vt.head.advance(16);
            const d: f32 = @floatFromInt(i % 50);
            vt.head.pointerMove(win, cx + 100 + d, cy + 100 + d / 2);
            const t0 = nowNs();
            vt.eval("update");
            slot.* = nowNs() - t0;
        }
        vt.head.pointerButton(win, 2, false);
        report("vector-10000-pan", buf[0..runs]);
        // The center of the red rectangle, in the window of the canvas.
        vt.eval("vector::view::fit .c; update");
        var at: [2]f32 = undefined;
        for (&at, [_][]const u8{ "lindex [.c view unmap 330 225] 0", "lindex [.c view unmap 330 225] 1" }) |*v, script| {
            const r = vt.it.eval(script) catch unreachable;
            v.* = try std.fmt.parseFloat(f32, try vt.it.str(r));
        }
        const px = cx + at[0];
        const py = cy + at[1];
        vt.head.pointerMove(win, px, py);
        vt.head.pointerButton(win, 1, true);
        vt.eval("update");
        for (buf[0..runs], 0..) |*slot, i| {
            vt.head.advance(16);
            const d: f32 = @floatFromInt(i % 80);
            vt.head.pointerMove(win, px + d, py + d / 2);
            const t0 = nowNs();
            vt.eval("update");
            slot.* = nowNs() - t0;
        }
        vt.head.pointerButton(win, 1, false);
        report("vector-10000-drag", buf[0..runs]);
        vt.eval("if {[lindex [.c coords $id] 0] == 300} { error {the drag did not move the shape} }");
    }

    // idle-1000: App.frame with no dirty flag.
    {
        const runs = 400;
        const root = w.app.root.?;
        for (buf[0..runs]) |*slot| {
            const t0 = nowNs();
            var k: u32 = 0;
            while (k < 10000) : (k += 1) std.mem.doNotOptimizeAway(try w.app.frame(root));
            slot.* = @divTrunc(nowNs() - t0, 10000);
        }
        report("idle-1000", buf[0..runs]);
    }

    // ttk-hover-1000: as anim-hover-1000, with 1 000 ttk::label and ttk::button widgets and a
    // map of ttk::style that gives the hover color.
    {
        var aw: World = undefined;
        try aw.it.init(gpa);
        aw.head = try ztk.headless.Headless.init(gpa);
        aw.app = try ztk.App.init(gpa, &aw.it, .{ .platform = aw.head.platform(), .io = io, .animations = true });
        defer aw.deinit();
        aw.head.skip_draw = true;
        aw.eval("ztk::style add {Button { transition: background-color 200ms ease }}; ttk::style map TButton -background {active #ff0000}");
        aw.eval("for {set i 0} {$i < 1000} {incr i} {" ++
            " if {$i % 2} { ttk::label .w$i -text w$i -width 4 } else { ttk::button .w$i -text b$i -width 4 };" ++
            " grid .w$i -row [expr {$i / 40}] -column [expr {$i % 40}] }; update");
        const runs = 200;
        const a = aw.app.find(".w0").?;
        const b2 = aw.app.find(".w2").?;
        for (buf[0..runs], 0..) |*slot, i| {
            if (i % 10 == 0) {
                const tg = if ((i / 10) % 2 == 0) b2 else a;
                aw.head.pointerMove(aw.app.window.?, @floatFromInt(tg.geom.x + 2), @floatFromInt(tg.geom.y + 2));
            }
            aw.head.advance(16);
            const t0 = nowNs();
            aw.eval("update");
            slot.* = nowNs() - t0;
        }
        report("ttk-hover-1000", buf[0..runs]);
    }

    // type-entry: one key in an entry.
    {
        var e: World = undefined;
        try e.init(io);
        defer e.deinit();
        e.head.skip_draw = true;
        e.eval("entry .e; grid .e; focus .e; update");
        const runs = 200;
        for (buf[0..runs]) |*slot| {
            const t0 = nowNs();
            try e.head.typeText(e.app.window.?, "a");
            e.eval("update");
            slot.* = nowNs() - t0;
        }
        report("type-entry", buf[0..runs]);
    }

    // demo-start: from App.init to the end of the first frame of the smoke script.
    {
        const script = try std.Io.Dir.cwd().readFileAlloc(io, "tests/scripts/smoke.tcl", gpa, .limited(1 << 20));
        defer gpa.free(script);
        var s: [20]i64 = undefined;
        for (&s) |*slot| {
            const t0 = nowNs();
            var d: World = undefined;
            try d.init(io);
            d.eval(script);
            d.eval("update");
            slot.* = nowNs() - t0;
            d.deinit();
        }
        report("demo-start", &s);
    }

    // cpu-render-demo: the CPU renderer alone on the scene of the first 1000 widgets.
    {
        w.head.skip_draw = false;
        w.eval(".w1 configure -text cccc; update");
        const frame = w.app.render.lastFrame();
        const sc = &frame.scene;
        const img = try gpa.alloc(u8, @as(usize, sc.width) * sc.height * 4);
        defer gpa.free(img);
        var out: ztk.renderer.Image = .{ .width = sc.width, .height = sc.height, .pixels = img };
        var atlas = ztk.atlas.Atlas.init(gpa);
        defer atlas.deinit();
        for (frame.patches.items) |p| try atlas.applyPatch(p);
        const runs = 50;
        for (buf[0..runs]) |*slot| {
            const t0 = nowNs();
            ztk.cpu.render(sc, &atlas, &out);
            slot.* = nowNs() - t0;
        }
        report("cpu-render-demo", buf[0..runs]);
    }
}
