//! Tests of event patterns, the binding table, `bind`, `bindtags`,
//! `event generate`, and the dispatch of backend events. The expected
//! values and messages are from `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const ztcl = @import("ztcl");
const bind = @import("../bind.zig");
const dispatch = @import("../dispatch.zig");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn setup(h: *Harness) !void {
    try h.init();
    _ = try h.eval("frame .f -width 100 -height 100; label .b -text B; grid .f; grid .b; focus .f; set log {}; update");
}

fn log(h: *Harness) ![]const u8 {
    return h.eval("set log");
}

test "bind-pattern: equal forms and modifiers" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const it = &h.it;
    const b1 = try bind.parsePattern(it, "<1>");
    const b2 = try bind.parsePattern(it, "<Button-1>");
    const b3 = try bind.parsePattern(it, "<ButtonPress-1>");
    try t.expectEqual(b1.type, b2.type);
    try t.expectEqual(b1.detail, b3.detail);
    const k1 = try bind.parsePattern(it, "a");
    const k2 = try bind.parsePattern(it, "<a>");
    const k3 = try bind.parsePattern(it, "<Key-a>");
    const k4 = try bind.parsePattern(it, "<KeyPress-a>");
    try t.expectEqual(k1.detail, k2.detail);
    try t.expectEqual(k3.detail, k4.detail);
    try t.expectEqual(k1.detail, k4.detail);
    const cs = try bind.parsePattern(it, "<Control-Shift-a>");
    try t.expect(cs.mods.control and cs.mods.shift);
    try t.expectEqual(@as(u8, 2), (try bind.parsePattern(it, "<Double-1>")).count);
    try t.expect((try bind.parsePattern(it, "<<Foo>>")).type == .virtual);
    // Tk looks up the window before it reads the pattern.
    _ = try h.eval("frame .f");
    try t.expectEqualStrings("bad event type or keysym \"Foo\"", try h.evalError("bind .f <Foo-1> x"));
    try t.expectEqualStrings("bad button number \"9\"", try h.evalError("bind .f <Button-9> x"));
    const seq = try bind.parsePattern(it, "<Control-x><Control-s>");
    try t.expectEqual(@as(usize, 1), seq.prefix.len);
    try t.expect(seq.prefix[0].mods.control and seq.mods.control);
    try t.expectEqual(@as(usize, 2), (try bind.parsePattern(it, "abc")).prefix.len);
    try t.expectEqualStrings("virtual events may not be composed", try h.evalError("bind .f <<A>><1> x"));
    try t.expectEqualStrings("virtual events may not be composed", try h.evalError("bind .f <1><<A>> x"));
    try t.expectEqualStrings("bad event type or keysym \"Foo\"", try h.evalError("bind .f <1><Foo> x"));
    try t.expectEqualStrings("missing \">\" in binding", try h.evalError("bind .f <1><2 x"));
    try t.expectEqualStrings("no event type or button # or keysym", try h.evalError("bind .f <> x"));
    try t.expectEqualStrings("no event type or button # or keysym", try h.evalError("bind .f < x"));
    try t.expectEqualStrings("extra characters after detail in binding", try h.evalError("bind .f <1-2> x"));
}

test "bind-pattern: formatPattern" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var buf: [64]u8 = undefined;
    const cases = [_][2][]const u8{
        .{ "<Button-1>", "<Button-1>" },
        .{ "<Key>", "<Key>" },
        .{ "<Control-Shift-Key-a>", "<Control-Shift-Key-a>" },
        .{ "a", "a" },
        .{ "<Key-space>", "<Key-space>" },
        .{ "<Double-1>", "<Double-Button-1>" },
        .{ "<B1-Motion>", "<B1-Motion>" },
        .{ "<<Foo>>", "<<Foo>>" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], bind.formatPattern(try bind.parsePattern(&h.it, c[0]), &buf));
}

test "bind-subst: the fields of a press" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    const w = h.app.find(".f").?;
    var ev: bind.WidgetEvent = .{ .type = .button_press, .widget = w, .x = 5, .y = 6, .button = 2 };
    const out = try bind.substitute(t.allocator, "%x,%y,%b,%W,%T,%%", &ev);
    defer t.allocator.free(out);
    try t.expectEqualStrings("5,6,2,.f,4,%", out);
    const out2 = try bind.substitute(t.allocator, "%k %K %w %d %Z", &ev);
    defer t.allocator.free(out2);
    try t.expectEqualStrings("?? ?? ?? ?? Z", out2);
    // A field with a space is one word with a backslash and no braces, as
    // Tk quotes it, so it reads the same in a word in double quotes.
    var ev2: bind.WidgetEvent = .{ .type = .virtual, .widget = w, .data = "a b" };
    const out3 = try bind.substitute(t.allocator, "%d", &ev2);
    defer t.allocator.free(out3);
    try t.expectEqualStrings("a\\ b", out3);
}

test "bind: the tags run in order, and break stops them" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("bind .b <1> {lappend log w}; bind Label <1> {lappend log c}; bind . <1> {lappend log t}; bind all <1> {lappend log a}");
    _ = try h.eval("event generate .b <1>");
    try t.expectEqualStrings("w c t a", try log(&h));
    _ = try h.eval("set log {}; bind .b <1> {lappend log w; break}; event generate .b <1>");
    try t.expectEqualStrings("w", try log(&h));
    _ = try h.eval("set log {}; bind .b <1> {lappend log w; continue}; event generate .b <1>");
    try t.expectEqualStrings("w c t a", try log(&h));
}

test "bind: append, delete, and query" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("bind .b <1> {lappend log w}; bind .b <1> {+lappend log w2}; event generate .b <1>");
    try t.expectEqualStrings("w w2", try log(&h));
    try t.expectEqualStrings("lappend log w\nlappend log w2", try h.eval("bind .b <1>"));
    _ = try h.eval("bind .b <1> {}");
    try t.expectEqualStrings("", try h.eval("bind .b"));
    _ = try h.eval("bind .b <Button-1> x");
    try t.expectEqualStrings("x", try h.eval("bind .b <ButtonPress-1>"));
    _ = try h.eval("bind .f <Button-1> x1; bind .f <Key-b> x2; bind .f <Control-Shift-Key-a> x3; bind .f <Key> x4; bind .f a x5");
    try t.expectEqualStrings("a <Key> <Control-Shift-Key-a> b <Button-1>", try h.eval("bind .f"));
    try t.expectEqualStrings("wrong # args: should be \"bind window ?pattern? ?command?\"", try h.evalError("bind"));
    // A path of a window that does not exist is an error; a class or a
    // name with no dot is valid with no window.
    for ([_][]const u8{ "bind .nowindow <Button-1> {}", "bind .nowindow <Button-1>", "bind .nowindow" }) |s| {
        try t.expectEqualStrings("bad window path name \".nowindow\"", try h.evalError(s));
    }
    try t.expectEqualStrings("TK LOOKUP WINDOW .nowindow", try h.eval("catch {bind .nowindow <Button-1> {}} m o; dict get $o -errorcode"));
    _ = try h.eval("bind Foo <Button-1> {}; bind all <Button-1> {}; bind somename <Button-1> {}");
}

test "bind: the most specific pattern wins" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("bind .f <Key> {lappend log any}; bind .f <Key-a> {lappend log a}; bind .f <Control-Key-a> {lappend log ca}");
    _ = try h.eval("event generate .f <Key-a>; event generate .f <Control-Key-a>; event generate .f <Key-b>");
    try t.expectEqualStrings("a ca any", try log(&h));
}

test "bind: double click" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("bind .f <1> {lappend log S}; bind .f <Double-1> {lappend log D}");
    _ = try h.eval("event generate .f <1>; event generate .f <1>");
    try t.expectEqualStrings("S D", try log(&h));
}

test "bind: virtual events and bindtags" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("bind .f <<Foo>> {lappend log v%d}; event generate .f <<Foo>> -data hello");
    try t.expectEqualStrings("vhello", try log(&h));
    try t.expectEqualStrings(".b Label . all", try h.eval("bindtags .b"));
    _ = try h.eval("bindtags .b {.b all}");
    try t.expectEqualStrings(".b all", try h.eval("bindtags .b"));
    _ = try h.eval("bindtags .b {}");
    try t.expectEqualStrings(".b Label . all", try h.eval("bindtags .b"));
    try t.expectEqualStrings(". Ztk all", try h.eval("bindtags ."));
    try t.expectEqualStrings("bad window path name \".zz\"", try h.evalError("event generate .zz <1>"));
    try t.expectEqualStrings("bad window path name \".zz\"", try h.evalError("bindtags .zz"));
    // -warp moves the pointer that ztk reports to the event, in the
    // coordinates of `winfo rootx` and `winfo rooty`; the window {} is the screen.
    try t.expectEqualStrings("", try h.eval("event generate {} <Motion> -x 7 -y 9 -warp 1"));
    try t.expectEqualStrings("7 9", try h.eval("winfo pointerxy ."));
    try t.expectEqualStrings("1", try h.eval("update; event generate .f <Motion> -x 3 -y 4 -warp 1; expr {[winfo pointerxy .] eq [list [expr {[winfo rootx .f] + 3}] [expr {[winfo rooty .f] + 4}]]}"));
    try t.expectEqualStrings("expected boolean value but got \"maybe\"", try h.evalError("event generate .f <Motion> -warp maybe"));
    try t.expectEqualStrings("bad option \"-bogus\": must be -when, -above, -borderwidth, -button, -count, -data, -delta, -detail, -focus, -height, -keycode, -keysym, -mode, -override, -place, -root, -rootx, -rooty, -sendevent, -serial, -state, -subwindow, -time, -warp, -width, -window, -x, or -y", try h.evalError("event generate .f <1> -bogus 1"));
    try t.expectEqualStrings("value for \"-x\" missing", try h.evalError("event generate .f <1> -x"));
    try t.expectEqualStrings("wrong # args: should be \"event generate window event ?-option value ...?\"", try h.evalError("event generate .f"));
    try t.expectEqualStrings("bad -when value \"later\": must be now, head, mark, or tail", try h.evalError("event generate .f <Motion> -when later"));
    try t.expectEqualStrings("", try h.eval("event add <<X>> <1>"));
    try t.expectEqualStrings("<Button-1>", try h.eval("event info <<X>>"));
    _ = try h.eval("event delete <<X>> <1>");
    try t.expectEqualStrings("", try h.eval("event info <<X>>"));
}

test "dispatch: pointer movement runs Enter and Leave" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    const f = h.app.find(".f").?;
    const b = h.app.find(".b").?;
    _ = try h.eval("bind .f <Enter> {lappend log E%x,%y}; bind .f <Leave> {lappend log L}; bind .b <Enter> {lappend log BE}");
    h.head.pointerMove(h.win, @floatFromInt(f.geom.x + 7), @floatFromInt(f.geom.y + 9));
    try h.update();
    try t.expectEqualStrings("E7,9", try log(&h));
    try t.expect(f.state.hover);
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 1), @floatFromInt(b.geom.y + 1));
    try h.update();
    try t.expectEqualStrings("E7,9 L BE", try log(&h));
    try t.expect(!f.state.hover);
    try t.expect(b.state.hover);
}

test "dispatch: crossing events reach the windows between and give the detail of X (ztk#1851)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(
        \\toplevel .t; wm geometry .t 200x200+0+0
        \\frame .t.a -width 100 -height 100; place .t.a -x 0 -y 0
        \\frame .t.a.b -width 50 -height 50; place .t.a.b -x 0 -y 0
        \\frame .t.c -width 40 -height 40; place .t.c -x 150 -y 150
        \\update
        \\set log {}
        \\bind all <Enter> {lappend log "E %d %W"}
        \\bind all <Leave> {lappend log "L %d %W"}
        \\proc to {x y} {set ::log {}; event generate .t <Motion> -warp 1 -x $x -y $y; update; return $::log}
    );
    // From the root of the screen down to a window.
    try t.expectEqualStrings("{E NotifyVirtual .t} {E NotifyVirtual .t.a} {E NotifyAncestor .t.a.b}", try h.eval("to 10 10"));
    // To a window of another branch: up to the common parent, then down.
    try t.expectEqualStrings("{L NotifyNonlinear .t.a.b} {L NotifyNonlinearVirtual .t.a} {E NotifyNonlinear .t.c}", try h.eval("to 160 160"));
    // To a parent, then to its child.
    try t.expectEqualStrings("{L NotifyNonlinear .t.c} {E NotifyNonlinear .t.a}", try h.eval("to 70 70"));
    try t.expectEqualStrings("{L NotifyInferior .t.a} {E NotifyAncestor .t.a.b}", try h.eval("to 10 10"));
    try t.expectEqualStrings("{L NotifyAncestor .t.a.b} {E NotifyInferior .t.a}", try h.eval("to 70 70"));
    // The Enter of a warp comes at the idle time, after a binding.
    try t.expectEqualStrings("", try h.eval("set log {}; event generate .t <Motion> -warp 1 -x 10 -y 10; set log"));
    _ = try h.eval("update");
    // A deleted window under the pointer: its parent gets Enter at the
    // idle time, and the deleted window gets no Leave.
    try t.expectEqualStrings("", try h.eval("set log {}; destroy .t.a.b; set log"));
    try t.expectEqualStrings("{E NotifyInferior .t.a}", try h.eval("update; set log"));
}

test "dispatch: a press holds the pointer until the release" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    const f = h.app.find(".f").?;
    const b = h.app.find(".b").?;
    _ = try h.eval("bind .f <Motion> {lappend log FM}; bind .f <ButtonRelease-1> {lappend log FR}; bind .b <Enter> {lappend log BE}; bind .b <Motion> {lappend log BM}");
    h.head.pointerMove(h.win, @floatFromInt(f.geom.x + 5), @floatFromInt(f.geom.y + 5));
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    try t.expect(f.state.pressed);
    try t.expect(f.state.hover);
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 1), @floatFromInt(b.geom.y + 1));
    try h.update();
    try t.expect(!f.state.hover);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expect(!f.state.pressed);
    try t.expectEqualStrings("FM FM FR BE", try log(&h));
}

test "dispatch: errors, deleted widgets, and Destroy" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("proc bgerror {m} {lappend ::log E:$m}");
    _ = try h.eval("bind .f <1> {error boom}; event generate .f <1>; update idletasks");
    try t.expectEqualStrings("E:boom", try log(&h));
    _ = try h.eval("set log {}; bind .f <2> {destroy .f; lappend log first}; bind Frame <2> {lappend log later}; event generate .f <2>");
    try t.expectEqualStrings("first", try log(&h));
    try t.expectEqualStrings("0", try h.eval("winfo exists .f"));
    _ = try h.eval("set log {}; frame .g; bind .g <Destroy> {lappend log gone}; destroy .g");
    try t.expectEqualStrings("gone", try log(&h));
}

test "dispatch: a resize runs Configure with the size" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("bind . <Configure> {lappend log %w,%h}");
    h.head.resize(h.win, .{ .w = 321, .h = 222 });
    try h.update();
    try t.expect(std.mem.endsWith(u8, try log(&h), "321,222"));
}

test "dispatch: motion events collapse and no key is lost" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    const f = h.app.find(".f").?;
    _ = try h.eval("bind .f <Motion> {lappend log %x}");
    const x0: f32 = @floatFromInt(f.geom.x);
    const y0: f32 = @floatFromInt(f.geom.y + 3);
    var i: u32 = 1;
    while (i <= 5) : (i += 1) h.head.pointerMove(h.win, x0 + @as(f32, @floatFromInt(i)), y0);
    try h.update();
    try t.expectEqualStrings("5", try log(&h));
    _ = try h.eval("set log {}");
    h.head.pointerMove(h.win, x0 + 1, y0);
    h.head.pointerMove(h.win, x0 + 2, y0);
    h.head.pointerMove(h.win, x0 + 3, y0);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerMove(h.win, x0 + 4, y0);
    h.head.pointerMove(h.win, x0 + 5, y0);
    _ = try h.eval("bind .f <1> {lappend log P%x}");
    try h.update();
    try t.expectEqualStrings("3 P3 5", try log(&h));
    _ = try h.eval("set log {}; set n 0; bind . <Key> {incr n}; bind . <Key> {+lappend log %K}");
    i = 0;
    while (i < 200) : (i += 1) try h.head.press(h.win, "a");
    try h.update();
    try t.expectEqualStrings("200", try h.eval("set n"));
}

test "bind-subst: %K of a key whose name is its character is one word (#2545)" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    const text = "a{b}c[d]e\"f;g$h\\i j";
    _ = try h.it.setVar("typed_text", .{ .str = text });
    for ([_][]const u8{ "typed %K", "typed \"%K\"", "typed %A" }) |script| {
        _ = try h.it.setVar("script", .{ .str = script });
        // Each key gives one word and no error, and the entry has each character.
        try t.expectEqualStrings("19 {} 1", try h.eval(
            \\catch {destroy .e}; set n 0; set errs {}
            \\proc typed {word} { incr ::n }
            \\interp bgerror {} {apply {{m o} { lappend ::errs $m }}}
            \\grid [entry .e]; bind .e <Key> $script; update; focus -force .e; update
            \\ztk::inject . text $typed_text; update
            \\list $n $errs [string equal [.e get] $typed_text]
        ));
    }
}

test "bind-speed: 100000 motion events" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    const f = h.app.find(".f").?;
    _ = try h.eval("bind .f <Motion> {incr n}; set n 0");
    h.head.pointerMove(h.win, @floatFromInt(f.geom.x + 1), @floatFromInt(f.geom.y + 1));
    try h.update();
    _ = try h.eval("set n 0");
    const t0 = std.Io.Clock.awake.now(t.io);
    var i: u32 = 0;
    while (i < 100000) : (i += 1) {
        dispatch.handle(h.app, .{ .motion = .{ .window = h.win, .x = @floatFromInt(f.geom.x + @as(i32, @intCast(i % 50))), .y = @floatFromInt(f.geom.y + 2), .mods = .{}, .time_ms = 0 } });
    }
    const ns = t0.untilNow(t.io, .awake).toNanoseconds();
    const ms = @as(f64, @floatFromInt(ns)) / 1e6;
    tst.note("bind-speed: {d:.1} ms for 100000 motion events ({s})", .{ ms, @tagName(@import("builtin").mode) });
    try t.expectEqualStrings("100000", try h.eval("set n"));
    if (@import("builtin").mode == .fast) try t.expect(ms < 150.0);
}

const Counting = struct {
    inner: std.mem.Allocator,
    allocs: usize = 0,

    fn allocator(c: *Counting) std.mem.Allocator {
        return .{ .ptr = c, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }
    fn alloc(ctx: *anyopaque, len: usize, a: std.mem.Alignment, ra: usize) ?[*]u8 {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        c.allocs += 1;
        return c.inner.rawAlloc(len, a, ra);
    }
    fn resize(ctx: *anyopaque, m: []u8, a: std.mem.Alignment, n: usize, ra: usize) bool {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        c.allocs += 1;
        return c.inner.rawResize(m, a, n, ra);
    }
    fn remap(ctx: *anyopaque, m: []u8, a: std.mem.Alignment, n: usize, ra: usize) ?[*]u8 {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        c.allocs += 1;
        return c.inner.rawRemap(m, a, n, ra);
    }
    fn free(ctx: *anyopaque, m: []u8, a: std.mem.Alignment, ra: usize) void {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        c.inner.rawFree(m, a, ra);
    }
};

test "dispatch: a motion event with no binding allocates nothing" {
    const Headless = @import("../platform/headless.zig").Headless;
    const App = @import("../app.zig").App;
    var counting: Counting = .{ .inner = t.allocator };
    const gpa = counting.allocator();
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const head = try Headless.init(t.allocator);
    defer head.deinit();
    const app = try App.init(gpa, &it, .{ .platform = head.platform(), .io = t.io });
    defer app.deinit();
    _ = try it.eval("frame .f -width 100 -height 100; grid .f; update");
    const f = app.find(".f").?;
    // The first motion changes the hover. The second has the same target.
    const win = app.window.?;
    dispatch.handle(app, .{ .motion = .{ .window = win, .x = @floatFromInt(f.geom.x + 1), .y = @floatFromInt(f.geom.y + 1), .mods = .{}, .time_ms = 0 } });
    const before = counting.allocs;
    var i: u32 = 0;
    while (i < 1000) : (i += 1) {
        dispatch.handle(app, .{ .motion = .{ .window = win, .x = @floatFromInt(f.geom.x + 2 + @as(i32, @intCast(i % 10))), .y = @floatFromInt(f.geom.y + 2), .mods = .{}, .time_ms = 0 } });
    }
    try t.expectEqual(before, counting.allocs);
}

test "bind: a sequence of events matches the history, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f -width 50 -height 50; pack .f
        \\label .g -text a; pack .g
        \\focus .f; update
        \\set log {}
        \\proc ev {args} { event generate .f {*}$args }
        \\proc show {} { global log; set r $log; set log {}; return $r }
        \\bind .f <Control-x><Control-s> {lappend log xs}
        \\bind .f <Control-s> {lappend log s}
        \\bind .f abc {lappend log abc}
        \\bind .f ab {lappend log ab}
        \\bind .f <1><2> {lappend log b12}
        \\bind .f a<Return> {lappend log aret}
    );
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "lsort [bind .f]", "<Button-1><Button-2> <Control-Key-s> <Control-Key-x><Control-Key-s> a<Key-Return> ab abc" },
        .{ "bind .f <Control-x><Control-s>", "lappend log xs" },
        .{ "bind .f abc", "lappend log abc" },
        // The longer sequence runs, and the binding of the last event does not.
        .{ "ev <Control-x>; ev <Control-s>; show", "xs" },
        .{ "ev <Control-s>; show", "s" },
        // A key release, the press of a modifier key, and an event of another type are skipped.
        .{ "ev <Control-x>; ev <KeyRelease-x> -state 4; ev <Key-Control_L>; ev <Control-s>; show", "xs" },
        .{ "ev <Control-x>; ev <Motion>; ev <Enter>; ev <Control-s>; show", "xs" },
        .{ "ev <Control-x>; event generate .f <<Foo>>; ev <Control-s>; show", "xs" },
        // Another key, a button, and an event of another widget end the sequence.
        .{ "ev <Control-x>; ev <Key-q>; ev <Control-s>; show", "s" },
        .{ "ev <Control-x>; ev <1>; ev <Control-s>; show", "s" },
        .{ "ev <Control-x>; event generate .g <Key-z>; ev <Control-s>; show", "s" },
        .{ "ev <Control-x>; event generate .g <Motion>; ev <Control-s>; show", "s" },
        .{ "ev <Control-x>; event generate .g <Configure>; ev <Control-s>; show", "s" },
        .{ "ev x; ev <Control-s>; show", "s" },
        .{ "ev a; ev b; ev c; show", "ab abc" },
        .{ "ev a; ev b; ev b; ev c; show", "ab" },
        // The second event of a run does not start a new one.
        .{ "ev a; ev a; ev b; ev c; show", "" },
        .{ "ev q; ev a; ev a; ev b; show", "" },
        .{ "ev <1>; ev <1>; ev <2>; show", "" },
        .{ "ev a; ev b; ev a; ev b; show", "ab ab" },
        .{ "ev b; ev b; ev a; ev b; ev c; show", "ab abc" },
        .{ "ev <1>; ev <ButtonRelease-1>; ev <2>; show", "b12" },
        .{ "ev <1>; ev a; ev <2>; show", "" },
        .{ "ev a; ev <Return>; show", "aret" },
        // A sequence is more specific than a pattern with more modifiers.
        .{ "bind .f <Control-b> {lappend log ctlb}; ev a; ev b -state 4; show", "ab" },
        .{ "bind .f <Control-x><Control-s> {}; lsort [bind .f]", "<Button-1><Button-2> <Control-Key-b> <Control-Key-s> a<Key-Return> ab abc" },
        .{ "ev <Control-x>; ev <Control-s>; show", "s" },
        // `event add` keeps a sequence, and the sequence runs no binding.
        .{ "event add <<Save>> <Control-x><Control-s>; event info <<Save>>", "<Control-Key-x><Control-Key-s>" },
        .{ "bind .f <Control-s> {}; bind .f <<Save>> {lappend log save}; ev <Control-x>; ev <Control-s>; show", "" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
    try t.expectEqualStrings("only one event specification allowed", try h.evalError("event generate .f <1><2>"));
    try t.expectEqualStrings("only one event specification allowed", try h.evalError("event generate .f ab"));
}

test "bind: a binding script with no % field still runs after collections of the interpreter" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set log {}; bind . <<Go>> {lappend ::log go}; bind . <Configure> {lappend ::log cfg}");
    _ = try h.eval("event generate . <<Go>>");
    // Each allocation now starts a collection. The compiled script of
    // the binding must stay: only the binding table of ztk names it.
    h.it.setGcStress(1);
    _ = try h.eval("set junk {}; for {set i 0} {$i < 200} {incr i} {lappend junk [string repeat x $i]}; unset junk");
    _ = try h.eval("event generate . <<Go>>; event generate . <<Go>>");
    try t.expectEqualStrings("go go go", try h.eval("set log"));
    // The same for a binding that the window system starts: a resize.
    _ = try h.eval("set log {}; wm geometry . 300x200; update; wm geometry . 320x240; update");
    try t.expect(std.mem.indexOf(u8, try h.eval("set log"), "cfg") != null);
    try t.expectEqualStrings("", h.err.items);
}

test "bind: a trackpad scroll is TouchpadScroll with the deltas of Tk 9, or MouseWheel for a script of Tk 8.6" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f -width 100 -height 100
        \\pack .f
        \\update
        \\bind .f <TouchpadScroll> {lappend ::log [tk::PreciseScrollDeltas %D]}
        \\set ::log {}
    );
    // 5 pixels right and 7 down: the deltas of Tk are toward the start.
    _ = try h.eval("ztk::inject . pan 50 50 5 7");
    try t.expectEqualStrings("{-5 -7}", try h.eval("set ::log"));
    // Fractions add up: two half pixels are one.
    _ = try h.eval("set ::log {}; ztk::inject . pan 50 50 0 -0.5; ztk::inject . pan 50 50 0 -0.5");
    try t.expectEqualStrings("{0 1}", try h.eval("set ::log"));
    // %D packs dx in the high 16 bits, as Tk 9 does.
    try t.expectEqualStrings("-3 4", try h.eval("event generate .f <TouchpadScroll> -delta [expr {(-3 << 16) | 4}] -x 1 -y 1; lindex $::log end"));
    // With no binding of TouchpadScroll, the scroll is MouseWheel: 120 for each 100 pixels.
    _ = try h.eval("bind .f <TouchpadScroll> {}; bind .f <MouseWheel> {lappend ::log wheel %D}; set ::log {}; ztk::inject . pan 50 50 0 -50");
    try t.expectEqualStrings("wheel 60", try h.eval("set ::log"));
}

test "bind: a trackpad scroll moves a listbox by its pixels, and xview and yview scroll take pixels" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\listbox .l -height 5
        \\for {set i 0} {$i < 200} {incr i} {.l insert end "line $i"}
        \\pack .l
        \\update
    );
    try t.expectEqualStrings("bad argument \"x\": must be units or pages", try h.evalError(".l yview scroll 1 x"));
    _ = try h.eval(".l yview scroll 40 pixels; update");
    const a = try h.eval("lindex [.l yview] 0");
    try t.expect(!std.mem.eql(u8, a, "0.0"));
    // A pan of 40 pixels up gives the view of before.
    _ = try h.eval("ztk::inject . pan 10 [expr {[winfo y .l] + 10}] 0 -40; update");
    try t.expectEqualStrings("0.0", try h.eval("lindex [.l yview] 0"));
}

test "bind: the event TouchpadScroll of Tk 9.0 is a known event type" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // gitk of git 2.56 binds it at its start, and the bind failed with
    // `bad event type or keysym "TouchpadScroll"`. ztk gives a scroll as
    // MouseWheel, so the script of the binding does not run.
    try t.expectEqualStrings("", try h.eval("bind . <TouchpadScroll> {lappend ::log touch %D}"));
    try t.expectEqualStrings("lappend ::log touch %D", try h.eval("bind . <TouchpadScroll>"));
    try t.expectEqualStrings("<TouchpadScroll>", try h.eval("bind ."));
    try t.expectEqualStrings("", try h.eval("bind . <Shift-TouchpadScroll> {set x 1}; bind all <TouchpadScroll> {set y 1}"));
    try t.expectEqualStrings("<TouchpadScroll> <Shift-TouchpadScroll>", try h.eval("lsort -decreasing [bind .]"));
    // A name that is no event type still has the error. With an empty
    // script, the delete of a bad pattern gives no error, as in Tk.
    try t.expectEqualStrings("bad event type or keysym \"TouchpadScrol\"", try h.evalError("bind . <TouchpadScrol> {set x 1}"));
    try t.expectEqualStrings("", try h.eval("bind . <TouchpadScrol> {}"));
}

test "bind-focus: the keyboard moves between toplevels and each keeps its focus" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; toplevel .t; entry .t.e; pack .t.e; focus .e; update");
    const app = h.app;
    const main = app.window.?;
    const second = app.winOf(app.lookup(".t").?).?;
    app.handleEvent(.{ .focus = .{ .window = main, .focused = false } });
    app.handleEvent(.{ .focus = .{ .window = second, .focused = true } });
    // The first focus of a toplevel goes to the toplevel, as in Tk.
    try t.expectEqualStrings(".t", try h.eval("focus"));
    _ = try h.eval("focus .t.e");
    app.handleEvent(.{ .focus = .{ .window = second, .focused = false } });
    try t.expectEqualStrings("", try h.eval("focus"));
    app.handleEvent(.{ .focus = .{ .window = main, .focused = true } });
    try t.expectEqualStrings(".e", try h.eval("focus"));
    // A gain that comes before the loss of the other window.
    app.handleEvent(.{ .focus = .{ .window = second, .focused = true } });
    try t.expectEqualStrings(".t.e", try h.eval("focus"));
    app.handleEvent(.{ .focus = .{ .window = main, .focused = false } });
    try t.expectEqualStrings(".t.e", try h.eval("focus"));
}

test "bind: the deltas of a trackpad fling move the content by their sum (#830)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 100 -scrollregion {0 0 200 5000} -yscrollincrement 0
        \\pack .c
        \\listbox .l -height 5
        \\for {set i 0} {$i < 400} {incr i} {.l insert end "line $i"}
        \\pack .l
        \\update
        \\set ::rh [expr {[lindex [.l bbox 1] 1] - [lindex [.l bbox 0] 1]}]
    );
    // The shape of a fling on a trackpad: the deltas of the fingers, then
    // the momentum that the system adds, each smaller than the one before,
    // with fractions of a pixel. Down is positive, as a platform gives it.
    _ = try h.eval(
        \\set ::fling {}
        \\set d 3.25
        \\foreach k {1 2 4 6 9 12 14 15 14 12} { lappend ::fling [expr {$d * $k}] }
        \\set d 44.5
        \\while {$d > 0.3} { lappend ::fling $d; set d [expr {$d * 0.86}] }
        \\set ::sum 0
        \\foreach v $::fling { set ::sum [expr {$::sum + $v}] }
        \\proc replay {w} {
        \\    set x [expr {[winfo x $w] + 10}]; set y [expr {[winfo y $w] + 10}]
        \\    foreach v $::fling { ztk::inject . pan $x $y 0 $v }
        \\    update
        \\}
    );
    // The canvas moves by the pixels: the fractions add up, so the view
    // ends at the whole part of the sum.
    _ = try h.eval("replay .c");
    try t.expectEqualStrings("1", try h.eval("expr {[.c canvasy 0] == int($::sum)}"));
    // The listbox moves by the same pixels: the first row in view is the
    // row at the sum.
    _ = try h.eval("replay .l");
    try t.expectEqualStrings("1", try h.eval("expr {[.l nearest 0] == int($::sum) / $::rh}"));
    try t.expectEqualStrings("1", try h.eval("expr {abs([lindex [.l yview] 0] * [.l size] * $::rh - int($::sum)) <= 1}"));
    // Each delta in the opposite sense brings both back to the start. The
    // fraction of a pixel that waits is one for all the widgets, so the
    // canvas can stop one pixel short.
    _ = try h.eval("set ::fling [lmap v $::fling {expr {-$v}}]; replay .c; replay .l");
    try t.expectEqualStrings("1 0", try h.eval("list [expr {[.c canvasy 0] <= 1}] [.l nearest 0]"));
}

test "bind: selection own gives a widget its window for event generate" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // As in wish: no window, no event. The owner of a selection has one.
    try t.expectEqualStrings("", try h.eval("set ::r {}; frame .f; bind .f <<X>> {set ::r fired}; event generate .f <<X>>; set ::r"));
    try t.expectEqualStrings("fired", try h.eval("selection own .f; event generate .f <<X>>; set ::r"));
    try t.expectEqualStrings("1", try h.eval("set ::n 0; listbox .l; .l insert end a; bind .l <<ListboxSelect>> {incr ::n}; .l selection set 0; event generate .l <<ListboxSelect>>; set ::n"));
}

test "bind: a warp of the screen and out of a window gives Enter and Leave (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A warp of the screen and a warp out of the window give Enter and
    // Leave, and `winfo pointerxy` keeps the place: event-c3f5c85322 of
    // event.test of Tk 9.1.
    _ = try h.eval(
        \\wm geometry . 200x200+100+100
        \\pack [frame .g -width 100 -height 200] -side right
        \\update
        \\event generate {} <Motion> -warp 1 -x 50 -y 50
        \\update
        \\set ::cr {}
        \\bind all <Enter> {append ::cr "E %W "}
        \\bind all <Leave> {append ::cr "L %W "}
    );
    try t.expectEqualStrings("E . 150 150", try h.eval("event generate {} <Motion> -warp 1 -x 150 -y 150; update; concat $::cr [winfo pointerxy .]"));
    try t.expectEqualStrings("L . 50 250", try h.eval("set ::cr {}; event generate . <Motion> -warp 1 -x -50 -y 150; update; concat $::cr [winfo pointerxy .]"));
}

test "bind: event generate computes %X and %Y from -x and -y" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\toplevel .t; wm geometry .t 200x100+40+50
        \\frame .t.a -width 50 -height 40; place .t.a -x 10 -y 5; update; focus -force .t.a; update
        \\foreach e {<Button-1> <Motion> <Enter> <Key-a> <<Foo>> <Configure>} { bind .t.a $e {set r "%x,%y %X,%Y"} }
        \\proc ev args { set ::r {}; event generate .t.a {*}$args; set ::r }
    );
    // Each expected value is the output of wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "ev <Button-1> -x 3 -y 4", "3,4 53,59" },
        .{ "ev <Motion> -x 3 -y 4", "3,4 53,59" },
        .{ "ev <Enter> -x 3 -y 4", "3,4 53,59" },
        .{ "ev <<Foo>> -x 3 -y 4", "3,4 53,59" },
        // -rootx and -rooty win over -x and -y, for each axis.
        .{ "ev <Button-1> -x 3 -y 4 -rootx 100", "3,4 100,59" },
        .{ "ev <Button-1> -rootx 100 -rooty 70", "0,0 100,70" },
        .{ "ev <Button-1>", "0,0 -1,-1" },
        .{ "ev <Button-1> -x 3", "3,0 53,-1" },
        // A key gets %x and %y from its place on the screen.
        .{ "ev <Key-a> -x 3 -y 4", "3,4 53,59" },
        .{ "ev <Key-a> -rootx 100 -rooty 70", "50,15 100,70" },
        .{ "ev <Key-a>", "-51,-56 -1,-1" },
        .{ "ev <Configure> -x 3 -y 4", "3,4 ??,??" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "bind: a sequence starts over after a match, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f -width 50 -height 50; frame .g -width 9 -height 9; pack .f .g; update; focus -force .f; update
        \\proc keys {pat word} {
        \\    bind .f <Key> {}; foreach p [bind .f] { bind .f $p {} }
        \\    set ::r {}; set ::i 0; event generate .g <Enter>
        \\    bind .f $pat {lappend ::r $::i}
        \\    foreach c [split $word {}] { incr ::i; event generate .f <Key-$c>; event generate .f <KeyRelease-$c> }
        \\    return $::r
        \\}
    );
    // The numbers of the key presses that ran the binding in wish 8.6.16 and 9.1.
    const cases = [_][2][]const u8{
        .{ "keys gg gggggg", "2 4 6" },
        .{ "keys gg gggagg", "2 6" },
        .{ "keys ggg gggggg", "3 5" },
        .{ "keys ab aab", "" },
        .{ "keys ab aaab", "4" },
        .{ "keys ab ababab", "2 4 6" },
        .{ "keys aba ababab", "3 5" },
        .{ "keys <Key><Key> gagaga", "2 4 6" },
        // The state of a long run, past the events that the history keeps.
        .{ "keys gg [string repeat g 41]", "2 4 6 8 10 12 14 16 18 20 22 24 26 28 30 32 34 36 38 40" },
        // A new binding starts with the events after it, and other events do not end a run.
        .{ "keys x {}; event generate .f <Key-a>; bind .f ab {lappend r AB}; event generate .f <Key-b>; set r", "" },
        .{ "keys gg g; for {set k 0} {$k < 60} {incr k} { event generate .f <Motion> -x $k }; incr i; event generate .f <Key-g>; set r", "2" },
        .{ "keys x {}; bind .f <Enter><Button> {lappend r EB}; event generate .f <Enter>; event generate .f <Button-1>; event generate .f <ButtonRelease-1>; event generate .f <Button-1>; set r", "EB" },
        // A nested event does not hide the state from the later tags.
        .{ "keys x {}; bind .f g {event generate .f <<V>>; lappend r g}; bind all gg {lappend r all}; for {set k 0} {$k < 5} {incr k} { event generate .f <Key-g> }; bind all gg {}; set r", "g g all g g all g" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "bind: the counts of Double and Triple, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f -width 60 -height 60; pack .f; update; focus -force .f; update
        \\set t 10000
        \\proc ev {pat args} {
        \\    foreach p [bind .f] { bind .f $p {} }
        \\    set ::r {}; set ::i 0; incr ::t 5000
        \\    bind .f $pat {lappend ::r $::i}
        \\    foreach e $args { incr ::i; incr ::t 20; set x 5; regexp {(.*)@(.*)} $e -> e x; event generate .f <$e> -time $::t -x $x -y 5 }
        \\    return $::r
        \\}
    );
    // The numbers of the events that ran the binding in wish 8.6.16 and 9.1.
    const cases = [_][2][]const u8{
        // Double of any key needs the same key.
        .{ "ev <Double-Key> Key-h Key-i", "" },
        .{ "ev <Double-Key> Key-a Key-b Key-b Key-a Key-a", "3 5" },
        .{ "ev <Triple-Key> Key-a Key-b Key-a Key-b", "" },
        .{ "ev <Double-Key> Key-a Key-Shift_L Key-a", "" },
        // The same key with and without Shift is one key.
        .{ "ev <Double-Key> Key-a Key-A Key-b Key-B", "2 4" },
        .{ "ev <Double-Key> Key-1 Key-exclam", "2" },
        .{ "ev <Double-a> Key-A Key-a", "2" },
        .{ "ev <Double-A> Key-a Key-A Key-a", "2" },
        .{ "ev <Triple-a> Key-a Key-A Key-a", "3" },
        .{ "ev <Double-KeyRelease> Key-a KeyRelease-a Key-b KeyRelease-b Key-b KeyRelease-b", "6" },
        .{ "ev <Double-KeyRelease-a> KeyRelease-a Key-b KeyRelease-a", "3" },
        // Double of any button counts each button, near the last press.
        .{ "ev <Double-Button> Button-1 Button-3 Button-1", "2 3" },
        .{ "ev <Double-Button> Button-1 Button-1@30 Button-1@30", "3" },
        // A release counts the releases before it.
        .{ "ev <Double-ButtonRelease-1> ButtonRelease-1 ButtonRelease-1 ButtonRelease-1", "2 3" },
        .{ "ev <Triple-ButtonRelease-1> Button-1 Button-1 Button-1 ButtonRelease-1", "" },
        .{ "ev <Triple-ButtonRelease-1> Button-1 ButtonRelease-1 Button-1 ButtonRelease-1 Button-1 ButtonRelease-1", "6" },
        .{ "ev <Double-ButtonRelease-1> ButtonRelease-1 Button-3 ButtonRelease-1", "3" },
        // An event of a key ends the counts of the buttons, and the reverse.
        .{ "ev <Double-Button-1> Button-1 KeyRelease-a Button-1", "" },
        .{ "ev <Double-Button-1> Button-1 Key-Shift_L Button-1", "3" },
        .{ "ev <Double-Key-a> Key-a ButtonRelease-1 Key-a", "" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "bind: an error of a binding goes to bgerror in the idle time, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 9 -height 9; pack .f; update; set log {}; proc bgerror m {lappend ::log bg:$m [lindex [split $::errorInfo \\n] 0]}");
    try t.expectEqualStrings("after bg:one one bg:two two idle", try h.eval("bind .f <<A>> {error one}; bind .f <<B>> {error two}; event generate .f <<A>>; event generate .f <<B>>; lappend log after; update idletasks; lappend log idle"));
    // The handler of interp bgerror gets the options of the error.
    try t.expectEqualStrings("three {MY CODE}", try h.eval("set log {}; interp bgerror {} [list apply {{m o} {set ::log [list $m [dict get $o -errorcode]]}}]; bind .f <<A>> {error three {} {MY CODE}}; event generate .f <<A>>; set errorCode x; update idletasks; set log"));
    // A break of the handler drops the errors that wait.
    try t.expectEqualStrings("one", try h.eval("set log {}; interp bgerror {} [list apply {{m o} {lappend ::log $m; return -code break}}]; bind .f <<A>> {error one}; event generate .f <<A>>; event generate .f <<B>>; update; set log"));
    // A later error is reported, also with no `update` in between.
    try t.expectEqualStrings("one two one", try h.eval("set log {}; foreach e {A B A} {event generate .f <<$e>>; update idletasks}; set log"));
}

// The numbers are the results of wish 8.6.16 and 9.1.
test "bind: a Double pattern inside a sequence takes two events at any time and place" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f -width 200 -height 60; pack .f; update; focus -force .f; update
        \\set t 10000
        \\proc ev {pat args} {
        \\    foreach p [bind .f] { bind .f $p {} }
        \\    set ::r {}; set ::i 0; incr ::t 5000; event generate .f <FocusOut>
        \\    bind .f $pat {lappend ::r $::i}
        \\    foreach e $args {
        \\        lassign [split $e @] c x late
        \\        if {$x eq {}} {set x 5}
        \\        incr ::i; incr ::t [expr {$late eq {} ? 20 : 900}]
        \\        event generate .f <[expr {[string is digit $c] ? "Button" : "Key"}]-$c> -time $::t -x $x -y 5 -rootx $x -rooty 5
        \\    }
        \\    return $::r
        \\}
    );
    const mid = "ev <Key-a><Double-Button-1><Key-a> ";
    const first = "ev <Double-Button-1><Key-a> ";
    const cases = [_]struct { []const u8, []const u8, []const u8 }{
        .{ mid, "a 1 1 a", "4" },
        .{ mid, "a 1 a", "" },
        // The second press comes late, or in another place.
        .{ mid, "a 1 1@5@late a", "4" },
        .{ mid, "a 1 1@90 a", "4" },
        .{ mid, "a 1 1 1 a", "" },
        .{ first, "1 1 a", "3" },
        // Other events between the presses do not start the count again.
        .{ first, "1 b 1 a", "4" },
        .{ first, "1 b 1@90@late a", "4" },
        .{ first, "1 2 1 a", "4" },
        // The last pattern takes one event with the count.
        .{ "ev <Key-a><Double-Button-1> ", "a 1 1@5@late", "" },
        .{ "ev <Key-a><Double-Button-1> ", "a 1 1", "3" },
        .{ "ev <Key-b><Quadruple-Button-1><Key-a> ", "b 1 1 1 1 a", "6" },
        // bind-32.8 of the Tk suite.
        .{ "ev <Key-a><Button-1><Double-Button-1><Button-1><Key-a> ", "a 1 1 1 1 a", "6" },
        .{ "ev <Button-1><Double-Button-1><Double-Button-1> ", "1 1 1 1 1 1 1 1 1 1 1 1", "4 7 10" },
        .{ "ev <Double-Button-1><Button-1><Double-Button-1><Button-1> ", "1 1 1 1 1 1 1 1 1 1 1 1", "6 9 12" },
    };
    for (cases) |c| {
        const script = try std.mem.concat(t.allocator, u8, &.{ c[0], c[1] });
        defer t.allocator.free(script);
        t.expectEqualStrings(c[2], try h.eval(script)) catch |e| {
            std.debug.print("script {s}\n", .{script});
            return e;
        };
    }
}

test "event: the standard virtual events have their keys, and the classes follow them (ztk#2557)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The names of wish 8.6.14 on X11.
    if (@import("builtin").os.tag == .linux) try t.expectEqualStrings("<<ContextMenu>> <<Copy>> <<Cut>> <<LineEnd>> <<LineStart>> <<NextChar>> <<NextLine>> <<NextPara>> <<NextWindow>> <<NextWord>> <<Paste>> <<PasteSelection>> <<PrevChar>> <<PrevLine>> <<PrevPara>> <<PrevWindow>> <<PrevWord>> <<Redo>> <<SelectAll>> <<SelectLineEnd>> <<SelectLineStart>> <<SelectNextChar>> <<SelectNextLine>> <<SelectNextPara>> <<SelectNextWord>> <<SelectNone>> <<SelectPrevChar>> <<SelectPrevLine>> <<SelectPrevPara>> <<SelectPrevWord>> <<ToggleSelection>> <<Undo>>", try h.eval("lsort [event info]"));
    // The level of Tcl gives the name of the key, also after the start.
    try t.expectEqualStrings("<Control-Key-slash>", try h.eval("event info <<SelectNone>>; event info <<SelectAll>>"));
    try h.it.setTclVersion(.v9_1);
    try t.expectEqualStrings("<Control-Key-/>", try h.eval("event info <<SelectAll>>"));
    _ = try h.eval("event delete <<SelectAll>> <Control-slash>; event add <<SelectAll>> <F5>");
    try t.expectEqualStrings("<Key-F5>", try h.eval("event info <<SelectAll>>"));
    // A deleted key does nothing in each class, and a new one works.
    _ = try h.eval("pack [text .t] [entry .e] [ttk::entry .n]; foreach w {.t .e .n} {$w insert end abc}; update");
    try t.expectEqualStrings("0 1 0 1", try h.eval("set r {}; foreach w {.e .n} {focus -force $w; event generate $w <Control-slash>; lappend r [$w selection present]; event generate $w <F5>; lappend r [$w selection present]}; set r"));
    try t.expectEqualStrings("{} {1.0 2.0}", try h.eval("focus -force .t; event generate .t <Control-slash>; set a [.t tag ranges sel]; event generate .t <F5>; list $a [.t tag ranges sel]"));
    // `bind all <Key-Tab> {}` does not stop the Tab key, as the class
    // `all` has <<NextWindow>>.
    try t.expectEqualStrings(".n", try h.eval("bind all <Key-Tab> {}; focus -force .e; event generate .e <Tab>; focus"));
    try t.expectEqualStrings(".n", try h.eval("event delete <<NextWindow>> <Tab>; event generate .n <Tab>; focus"));
    // Control-n moves down in a text on Linux, and only runs the command
    // of an app that binds it.
    if (@import("builtin").os.tag == .linux) {
        _ = try h.eval(".t delete 1.0 end; .t insert end a\\nb; .t mark set insert 1.0; focus -force .t; event generate .t <Control-n>");
        try t.expectEqualStrings("2.0", try h.eval(".t index insert"));
        try t.expectEqualStrings("1.0 1", try h.eval("bind . <Control-n> {incr ::new}; .t mark set insert 1.0; event generate .t <Control-n>; list [.t index insert] $::new"));
    }
}
