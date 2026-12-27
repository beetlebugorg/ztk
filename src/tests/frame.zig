//! Tests of the frame pipeline, `label`, and `wm`, with golden images.
//! The expected texts are from `wish` 8.6.16. The images are 240 by 120
//! logical pixels, drawn with the modern theme.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const testing_h = @import("../testing.zig");
const paint = @import("../paint.zig");
const t = std.testing;
const thread = @import("../render/thread.zig");

fn num(h: *Harness, script: []const u8) !i32 {
    return std.fmt.parseInt(i32, try h.eval(script), 10);
}

fn textWidth(h: *Harness, path: []const u8, text: []const u8) !i32 {
    const w = h.app.find(path).?;
    h.app.ensureStyle(w);
    const ins = paint.insets(&w.style);
    return paint.textSize(h.app, text, w.style.font).w + ins.horizontal();
}

test "frame: a label sizes the window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l -text Hello; grid .l");
    try t.expectEqualStrings("1", try h.eval("winfo width .l"));
    try h.update();
    const want = try textWidth(&h, ".l", "Hello");
    try t.expect(want > 10);
    try t.expectEqual(want, try num(&h, "winfo reqwidth .l"));
    try t.expectEqualStrings(try h.eval("winfo reqwidth ."), try h.eval("winfo width ."));
    try t.expectEqual(want, try num(&h, "winfo width ."));
}

test "frame: a longer text makes the window wider" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l -text Hi; grid .l; update");
    const before = try num(&h, "winfo width .");
    _ = try h.eval(".l configure -text {A much longer text}; update");
    try t.expect(try num(&h, "winfo width .") > before);
}

test "label: a text variable changes the text and the size" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set v one; label .m -textvariable v; grid .m; update");
    const w1 = try num(&h, "winfo width .");
    const quads1 = h.app.lastScene().quads.items.len;
    _ = try h.eval("set v {two words}; update");
    try t.expect(try num(&h, "winfo width .") > w1);
    try t.expect(h.app.lastScene().quads.items.len > quads1);
    _ = try h.eval("label .n -textvariable nv -text start");
    try t.expectEqualStrings("start", try h.eval("set nv"));
    _ = try h.eval("destroy .m; set v three; update");
    try t.expectEqualStrings("", h.err.items);
    // An unset variable keeps the last text.
    _ = try h.eval("unset nv; update");
    try t.expectEqualStrings("", h.err.items);
}

test "label: lines, characters, and options" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .a -text x; label .b -text {a\nb}; label .w -width 10; label .z -text 0");
    _ = try h.eval("grid .a .b .w .z; update");
    const one = try num(&h, "winfo reqheight .a");
    try t.expectEqual(2 * one, try num(&h, "winfo reqheight .b"));
    const zero = try num(&h, "winfo reqwidth .z");
    try t.expectEqual(10 * zero, try num(&h, "winfo reqwidth .w"));
    try t.expectEqualStrings("image \"x\" doesn't exist", try h.evalError("label .q -image x"));
    try t.expectEqualStrings("bad state \"foo\": must be active, disabled, or normal", try h.evalError(".a configure -state foo"));
    try t.expectEqualStrings("bad anchor \"foo\": must be n, ne, e, se, s, sw, w, nw, or center", try h.evalError(".a configure -anchor foo"));
    try t.expectEqualStrings("bad justification \"foo\": must be left, right, or center", try h.evalError(".a configure -justify foo"));
    try t.expectEqualStrings("expected integer but got \"x\"", try h.evalError(".a configure -width x"));
    try t.expectEqualStrings("expected integer but got \"1.5\"", try h.evalError(".a configure -height 1.5"));
}

test "wm: title, geometry, protocol, and state" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm title . Demo");
    try t.expectEqualStrings("Demo", try h.eval("wm title ."));
    _ = try h.eval("wm geometry . 300x200; update");
    try t.expectEqualStrings("300", try h.eval("winfo width ."));
    try t.expectEqualStrings("300x200+0+0", try h.eval("wm geometry ."));
    try t.expectEqualStrings("bad geometry specifier \"bogus\"", try h.evalError("wm geometry . bogus"));
    try t.expectEqualStrings("wrong # args: should be \"wm option window ?arg ...?\"", try h.evalError("wm title"));
    try t.expectEqualStrings("bad window path name \".zz\"", try h.evalError("wm title .zz"));
    try t.expectEqualStrings("bad option \"foo\": must be aspect, attributes, client, colormapwindows, command, deiconify, focusmodel, forget, frame, geometry, grid, group, iconbitmap, iconify, iconmask, iconname, iconphoto, iconposition, iconwindow, manage, maxsize, minsize, overrideredirect, positionfrom, protocol, resizable, sizefrom, stackorder, state, title, transient, or withdraw", try h.evalError("wm foo ."));
    // The attributes of Tk for the windowing system of the build.
    const attrs = if (std.mem.eql(u8, @import("../wm.zig").windowingSystem(), "win32"))
        "-alpha 1.0 -transparentcolor {} -disabled 0 -fullscreen 0 -toolwindow 0 -topmost 0"
    else if (std.mem.eql(u8, @import("../wm.zig").windowingSystem(), "aqua"))
        "-alpha 1.0 -fullscreen 0 -modified 0 -notify 0 -titlepath {} -topmost 0 -transparent 0 -type unsupported"
    else
        "-alpha 1.0 -topmost 0 -zoomed 0 -fullscreen 0 -type {}";
    try t.expectEqualStrings(attrs, try h.eval("wm attributes ."));
    // A backend with no zoomed state keeps the value, and the state stays
    // normal; on Windows it gives zoomed back, as Tk does (wm-state-2.18).
    const zoomed = if (std.mem.eql(u8, @import("../wm.zig").windowingSystem(), "win32")) "1 zoomed" else "1 normal";
    try t.expectEqualStrings(zoomed, try h.eval("wm attributes . -zoomed 1; wm state . zoomed; list [wm attributes . -zoomed] [wm state .]"));
    try t.expectEqualStrings("0", try h.eval("wm attributes . -zoomed 0; wm attributes . -zoomed"));
    const bad = if (std.mem.eql(u8, @import("../wm.zig").windowingSystem(), "win32"))
        "bad attribute \"-bogus\": must be -alpha, -transparentcolor, -disabled, -fullscreen, -toolwindow, or -topmost"
    else if (std.mem.eql(u8, @import("../wm.zig").windowingSystem(), "aqua"))
        "bad attribute \"-bogus\": must be -alpha, -fullscreen, -modified, -notify, -titlepath, -topmost, -transparent, or -type"
    else
        "bad attribute \"-bogus\": must be -alpha, -topmost, -zoomed, -fullscreen, or -type";
    try t.expectEqualStrings(bad, try h.evalError("wm attributes . -bogus"));
    // The attributes of Tk on macOS, whatever the system of the build.
    try t.expectEqualStrings("-alpha 1.0 -fullscreen 0 -modified 1 -notify 0 -titlepath {} -topmost 0 -transparent 0 -type unsupported", try h.eval(
        \\set ::ztk::priv::windowingsystem aqua
        \\wm attributes . -modified yes -type utility
        \\set r [wm attributes .]
        \\wm attributes . -modified 0
        \\unset ::ztk::priv::windowingsystem
        \\set r
    ));
    try t.expectEqualStrings("expected boolean value but got \"maybe\"", try h.evalError("set ::ztk::priv::windowingsystem aqua; wm attributes . -notify maybe"));
    _ = try h.eval("unset ::ztk::priv::windowingsystem");
    try t.expectEqualStrings("normal", try h.eval("wm state ."));
    try t.expectEqualStrings("withdrawn", try h.eval("wm withdraw .; wm state ."));
    try t.expectEqualStrings("normal", try h.eval("wm deiconify .; wm state ."));
    try t.expectEqualStrings("1 1", try h.eval("wm minsize ."));
    try t.expectEqualStrings("1 1", try h.eval("wm resizable ."));
    try t.expectEqualStrings(switch (@import("builtin").os.tag) {
        .windows => "win32",
        .macos => "aqua",
        else => "x11",
    }, try h.eval("tk windowingsystem"));
    try t.expectEqualStrings("headless", try h.eval("ztk::platform"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::platform ?os|form?\"", try h.evalError("ztk::platform os x"));
    try t.expectEqualStrings("bad option \"x\": must be form or os", try h.evalError("ztk::platform x"));
    try t.expectEqualStrings(@import("../wm.zig").osName(), try h.eval("ztk::platform os"));
    if (@import("builtin").os.tag == .linux) try t.expectEqualStrings("linux", try h.eval("ztk::platform os"));
    try t.expectEqualStrings("desktop", try h.eval("ztk::platform form"));
    try t.expectEqualStrings("unknown or ambiguous subcommand \"bogus\": must be appname, busy, caret, fontchooser, inactive, scaling, useinputmethods, or windowingsystem", try h.evalError("tk bogus"));
}

test "wm: a close event runs the protocol script, or deletes ." {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm protocol . WM_DELETE_WINDOW {set closed 1}");
    h.head.close(h.win);
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set closed"));
    try t.expectEqualStrings("1", try h.eval("winfo exists ."));
    _ = try h.eval("wm protocol . WM_DELETE_WINDOW {}");
    h.head.close(h.win);
    try h.update();
    // winfo fails once . is gone, as in Tk.
    try t.expect(h.app.root == null);
}

test "frame: a withdrawn toplevel draws nothing, and an idle frame does no work" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l -text Hello; grid .l; update");
    const drawn = h.head.frames_drawn;
    try t.expect(drawn >= 1);
    _ = try h.eval("update; update");
    try t.expectEqual(drawn, h.head.frames_drawn);
    try t.expect(!(try h.app.frame(h.app.root.?)));
    _ = try h.eval("wm withdraw .; .l configure -text Other; update");
    try t.expectEqual(drawn, h.head.frames_drawn);
    _ = try h.eval("wm deiconify .; update");
    try t.expectEqual(drawn + 1, h.head.frames_drawn);
}

test "frame: a text change of the same size does not arrange again" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .a -text one -width 6; label .b -text x; grid .a .b; update");
    const arranged = h.app.arrange_count;
    _ = try h.eval(".a configure -text two; update");
    try t.expectEqual(arranged, h.app.arrange_count);
    _ = try h.eval(".a configure -width 12; update");
    try t.expect(h.app.arrange_count > arranged);
}

test "frame: a resize changes the width of a sticky label" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l -text Hi; grid .l -sticky ew; grid columnconfigure . 0 -weight 1; update");
    const narrow = try num(&h, "winfo width .l");
    h.head.resize(h.win, .{ .w = 400, .h = 300 });
    try h.update();
    try t.expectEqual(@as(i32, 400), try num(&h, "winfo width .l"));
    try t.expect(narrow < 400);
}

test "frame: winfo rootx and rooty add the positions" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 100 -height 100; label .f.l -text x; grid .f -padx 10 -pady 20; grid .f.l -padx 3 -pady 4; update");
    try t.expectEqual(@as(i32, 10), try num(&h, "winfo x .f"));
    try t.expectEqual(@as(i32, 13), try num(&h, "winfo rootx .f.l"));
    try t.expectEqual(@as(i32, 24), try num(&h, "winfo rooty .f.l"));
    try t.expectEqualStrings("1", try h.eval("winfo ismapped .f.l"));
}

// ztk#1345: the place of the toplevel on the screen comes first. A backend
// that does not know it, as this one, gives the place of `wm geometry`. A
// widget of another toplevel adds the place of that toplevel only.
test "frame: winfo rootx and rooty start at the place of the toplevel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 100 -height 100; label .f.l -text x; grid .f -padx 10 -pady 20; grid .f.l -padx 3 -pady 4; wm geometry . +40+50; update");
    try t.expectEqual(@as(i32, 40), try num(&h, "winfo rootx ."));
    try t.expectEqual(@as(i32, 53), try num(&h, "winfo rootx .f.l"));
    try t.expectEqual(@as(i32, 74), try num(&h, "winfo rooty .f.l"));
    _ = try h.eval("toplevel .top; wm geometry .top +200+300; button .top.b -text b; pack .top.b -padx 5 -pady 6; update");
    try t.expectEqual(@as(i32, 205), try num(&h, "winfo rootx .top.b"));
    try t.expectEqual(@as(i32, 306), try num(&h, "winfo rooty .top.b"));
}

fn showGolden(h: *Harness, name: []const u8) !void {
    try h.update();
    const img = h.head.image(h.win).?;
    try testing_h.expectGolden(name, img, .{});
    try testing_h.expectScene(name, h.app.lastScene());
}

fn start(h: *Harness, script: []const u8) !void {
    try h.init();
    _ = try h.eval("wm geometry . 240x120");
    _ = try h.eval(script);
}

test "label-plain: one label" {
    var h: Harness = undefined;
    try start(&h, "label .l -text {Hello, world}; grid .l -padx 20 -pady 20");
    defer h.deinit();
    try showGolden(&h, "label-plain");
}

test "label-anchor: three anchors in a wide column" {
    var h: Harness = undefined;
    try start(&h, "foreach {n a} {a w b center c e} { label .$n -text $a -anchor $a -bg #dde6f5; grid .$n -sticky ew -pady 3 }; grid columnconfigure . 0 -weight 1");
    defer h.deinit();
    try showGolden(&h, "label-anchor");
}

test "label-colors: colors, a border, and a radius" {
    var h: Harness = undefined;
    try start(&h, "ztk::style add {.card { border: 2px solid #2563eb; border-radius: 8px; padding: 6px }}; label .a -text Colors -fg #ffffff -bg #c0392b; label .b -text Card -bg #fff7d6; ztk::class .b add card; grid .a .b -padx 10 -pady 20");
    defer h.deinit();
    try showGolden(&h, "label-colors");
}

test "label-grid: a 2 by 2 grid with padding" {
    var h: Harness = undefined;
    try start(&h, "foreach {n r c} {a 0 0 b 0 1 c 1 0 d 1 1} { label .$n -text $n$n -bg #e8e8ee; grid .$n -row $r -column $c -padx 8 -pady 6 }");
    defer h.deinit();
    try showGolden(&h, "label-grid");
}

test "label-disabled: a normal and a disabled label" {
    var h: Harness = undefined;
    try start(&h, "label .a -text Normal; label .b -text Disabled -state disabled; grid .a .b -padx 12 -pady 20");
    defer h.deinit();
    try showGolden(&h, "label-disabled");
}

test "label-scale2: the plain label at scale 2" {
    var h: Harness = undefined;
    try start(&h, "label .l -text {Hello, world}; grid .l -padx 20 -pady 20");
    defer h.deinit();
    h.head.setScale(h.win, 2);
    try showGolden(&h, "label-scale2");
}

test "wm: ztk::platform form of a touch screen is phone or tablet by its shorter side" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.platform.touch = true;
    h.app.screen_size = .{ .w = 390, .h = 844 };
    try t.expectEqualStrings("phone", try h.eval("ztk::platform form"));
    h.app.screen_size = .{ .w = 844, .h = 390 };
    try t.expectEqualStrings("phone", try h.eval("ztk::platform form"));
    h.app.screen_size = .{ .w = 820, .h = 1180 };
    try t.expectEqualStrings("tablet", try h.eval("ztk::platform form"));
    h.app.screen_size = .{ .w = 600, .h = 960 };
    try t.expectEqualStrings("tablet", try h.eval("ztk::platform form"));
    // With no screen size, the window of "." is the screen.
    h.app.screen_size = null;
    _ = try h.eval("wm geometry . 360x640; update");
    try t.expectEqualStrings("phone", try h.eval("ztk::platform form"));
    _ = try h.eval("wm geometry . 768x1024; update");
    try t.expectEqualStrings("tablet", try h.eval("ztk::platform form"));
    h.app.platform.touch = false;
}

test "inputTime: the time of an event from its milliseconds" {
    try t.expectEqual(@as(i64, 5_000_000 - 12_000), thread.inputTime(5_000_000, 4988));
    try t.expectEqual(@as(i64, 5_000_000), thread.inputTime(5_000_000, null));
    // A time after now or more than a second ago is of another clock.
    try t.expectEqual(@as(i64, 5_000_000), thread.inputTime(5_000_000, 5003));
    try t.expectEqual(@as(i64, 5_000_000), thread.inputTime(5_000_000, 3000));
    // The milliseconds wrap at 32 bits.
    const now: i64 = (@as(i64, 1) << 32) * 1000 + 3_000;
    try t.expectEqual(now - 5_000, thread.inputTime(now, std.math.maxInt(u32) - 1));
}

// ztk#1344: the keys that wait in the queue of the backend all go into
// the next frame. A burst of 23 keys in one poll gives one frame and one
// latency in place of one frame for each key, and the entry gets each key.
test "frame stats: a burst of keys in one poll gives one frame" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; focus -force .e; update");
    const app = h.app;
    const win = app.winOf(app.root.?).?;
    const r = app.render;
    const frames0 = app.frames;
    const n0 = r.input_count;
    const keys = "abcdefghijklmnopqrstuvw";
    for (keys) |c| {
        var k: @import("../base/event.zig").Event = .{ .key = .{ .window = win, .keysym = c, .keycode = 0, .pressed = true, .repeat = false, .mods = .{}, .time_ms = 0 } };
        k.key.text[0] = c;
        k.key.text_len = 1;
        try h.head.queue.append(h.head.gpa, k);
        k.key.pressed = false;
        try h.head.queue.append(h.head.gpa, k);
    }
    while (try app.doOneEvent(false)) {}
    try t.expectEqualStrings(keys, try h.eval(".e get"));
    try t.expectEqual(frames0 + 1, app.frames);
    try t.expectEqual(n0 + 1, r.input_count);
}

test "frame stats: a frame that shows an input event gives one latency" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; button .b -text go; place .b -x 10 -y 10; update");
    const r = h.app.render;
    const n0 = r.input_count;
    // A frame with no input gives none.
    _ = try h.eval(".b configure -text again; update");
    try t.expectEqual(n0, r.input_count);
    // Two events before one frame give one latency, from the first.
    _ = try h.eval("ztk::inject . motion 20 20; ztk::inject . motion 22 22; update");
    try t.expectEqual(n0 + 1, r.input_count);
    try t.expect(r.samples.?.input_us[n0 % r.samples.?.input_us.len] >= 0);
}

test "label: text-overflow ellipsis shortens a line to the box" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const w = h.app.find(".").?;
    h.app.ensureStyle(w);
    const font = paint.measureFont(h.app, w.style.font).?;
    var buf: [1024]u8 = undefined;
    const line = "Orbit Weather \u{2013} today and the next ten days";
    // A line that fits stays as it is.
    try t.expectEqualStrings(line, paint.fitLine(h.app, font, line, 10000, &buf));
    // A shorter box gives a start of the line with an ellipsis, in the box,
    // with no space before the ellipsis.
    const full = try textWidth(&h, ".", line) - paint.insets(&w.style).horizontal();
    const half = paint.fitLine(h.app, font, line, @divTrunc(full, 2), &buf);
    try t.expect(std.mem.endsWith(u8, half, "\u{2026}"));
    try t.expect(std.mem.startsWith(u8, line, half[0 .. half.len - 3]));
    try t.expect(half[half.len - 4] != ' ');
    try t.expect(try textWidth(&h, ".", half) - paint.insets(&w.style).horizontal() <= @divTrunc(full, 2));
    try t.expect(std.unicode.utf8ValidateSlice(half));
    // A cut inside the en dash moves back to its start.
    for (1..40) |n| try t.expect(std.unicode.utf8ValidateSlice(paint.fitLine(h.app, font, line, @intCast(n * 8), &buf)));
    // No room for a character: only the ellipsis.
    try t.expectEqualStrings("\u{2026}", paint.fitLine(h.app, font, line, 1, &buf));

    // A label with the property draws fewer glyphs than a clipped one.
    _ = try h.eval("label .a -text {" ++ line ++ "}; label .b -text {" ++ line ++ "}; place .a -x 0 -y 0 -width 80; place .b -x 0 -y 40 -width 80; update");
    const q0 = h.app.lastScene().quads.items.len;
    _ = try h.eval("ztk::style add {Label.cut { text-overflow: ellipsis; }}; ztk::class .a add cut; update");
    try t.expect(h.app.lastScene().quads.items.len < q0);
}

test "frame: -visual chooses the TrueColor or the DirectColor visual of the screen" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The values of X11: on Windows Tk differs.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("{truecolor 24} {directcolor 24} {truecolor 32}", try h.eval("winfo visualsavailable ."));
    try t.expectEqualStrings("{truecolor 24 0x21} {directcolor 24 0x22} {truecolor 32 0x23}", try h.eval("winfo visualsavailable . includeids"));
    _ = try h.eval("toplevel .a -visual {truecolor 32}; frame .a.f; toplevel .a2 -visual 0x23");
    try t.expectEqualStrings("truecolor 32 0x23 32 32 24", try h.eval("list [winfo visual .a] [winfo depth .a] [winfo visualid .a] [winfo depth .a.f] [winfo depth .a2] [winfo depth .]"));
    _ = try h.eval("toplevel .d -visual {directcolor 24}; frame .d.f; toplevel .c -visual .d; toplevel .b -visual best; toplevel .i -visual 0x22; frame .d.t -visual truecolor");
    try t.expectEqualStrings("directcolor 0x22 directcolor directcolor truecolor directcolor truecolor truecolor", try h.eval("list [winfo visual .d] [winfo visualid .d] [winfo visual .d.f] [winfo visual .c] [winfo visual .b] [winfo visual .i] [winfo visual .d.t] [winfo visual .]"));
    try t.expectEqualStrings("couldn't find an appropriate visual", try h.evalError("toplevel .x -visual 0x24"));
}

test "frame: -screen accepts the one display by each of its names" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings(".a", try h.eval("toplevel .a -screen :0.0"));
    try t.expectEqualStrings("couldn't connect to display \":99\"", try h.evalError("toplevel .b -screen :99"));
    _ = try h.eval("set ::env(DISPLAY) :99");
    try t.expectEqualStrings(".b", try h.eval("toplevel .b -screen :99"));
    try t.expectEqualStrings(".c", try h.eval("toplevel .c -screen :99.0"));
    try t.expectEqualStrings("1", try h.eval("catch {toplevel .d -screen :99.1}"));
    try t.expectEqualStrings("couldn't connect to display \"bogus\"", try h.evalError("toplevel .d -screen bogus"));
}

test "label: -textangle turns the text in each release" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .old -text Old -textangle 90");
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("label .l -text {Up the side} -textangle 90; ttk::label .t -text {Up the side} -textangle 90; pack .l .t; update");
    try t.expectEqualStrings("1 1", try h.eval("list [expr {[winfo reqheight .l] > [winfo reqwidth .l]}] [expr {[winfo reqheight .t] > [winfo reqwidth .t]}]"));
    try t.expectEqualStrings("-1.0", try h.eval(".l configure -textangle -1; .l cget -textangle"));
    try t.expectEqualStrings("", try h.eval("ttk::label .e; .e cget -textangle"));
    try t.expectEqualStrings("expected floating-point number but got \"\"", try h.evalError(".l configure -textangle {}"));
    try t.expectEqualStrings("expected floating-point number or \"\" but got \"A\"", try h.evalError(".t configure -textangle A"));
}

test "label: the spaces at the end of a line count when the line fits its wrap length (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The widths that wish 8.6 on Xvfb gives, as in unixfont-5.12 and
    // font-24.11 of the Tk suites.
    _ = try h.eval("set f {Courier -12}; set w5 [font measure $f 00000]; label .l -font $f -bd 0 -padx 0 -pady 0 -highlightthickness 0; pack .l");
    // Each case and the text whose width the label must have.
    const cases = [_][2][]const u8{
        .{ ".l config -text {000   } -wraplength 0", "000   " },
        .{ ".l config -text \"000   \\n000\" -wraplength 0", "000   " },
        .{ ".l config -text {000  } -wraplength $w5", "000  " },
        .{ ".l config -text {000   } -wraplength $w5", "000" },
        .{ ".l config -text {000            } -wraplength $w5", "000" },
        .{ ".l config -text {000            000} -wraplength $w5", "000" },
    };
    for (cases) |c| {
        _ = try h.eval(c[0]);
        const want = try std.fmt.allocPrint(t.allocator, "update; expr {{[winfo reqwidth .l] == [font measure $f {{{s}}}]}}", .{c[1]});
        defer t.allocator.free(want);
        try t.expectEqualStrings("1", try h.eval(want));
    }
}

test "label: a word wider than its wrap length breaks after its hyphen, or at a zero-width space (ztk#2561)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set f {Courier -12}; label .l -font $f -bd 0 -padx 0 -pady 0 -highlightthickness 0; pack .l");
    // Each text, the room in characters, and the lines that the label must have.
    const cases = [_][3][]const u8{
        // After the hyphen, which stays on the first line.
        .{ "Saskatchewan-Mississauga", "16", "Saskatchewan-\nMississauga" },
        // At the zero-width space, which goes away.
        .{ "SaskatchewanX\\u200bMississauga", "16", "SaskatchewanX\nMississauga" },
        // A space goes before a hyphen, and the word after it breaks then.
        .{ "to Saskatchewan-Mississauga", "16", "to\nSaskatchewan-\nMississauga" },
        // A part that is still too wide breaks at a letter, as before.
        .{ "Saskatchewan-Mississauga", "8", "Saskatch\newan-\nMississa\nuga" },
        // No break after a hyphen at the start, at the end, or beside a space.
        .{ "-Saskatchewanabc", "8", "-Saskatc\nhewanabc" },
        // A word that fits does not break at its hyphen.
        .{ "well-known fact", "10", "well-known\nfact" },
    };
    for (cases) |c| {
        const got = try std.fmt.allocPrint(t.allocator, ".l config -text \"{s}\" -wraplength [font measure $f [string repeat 0 {s}]]; update; set a [list [winfo reqwidth .l] [winfo reqheight .l]]; .l config -text \"{s}\" -wraplength 0; update; expr {{$a eq [list [winfo reqwidth .l] [winfo reqheight .l]]}}", .{ c[0], c[1], c[2] });
        defer t.allocator.free(got);
        t.expectEqualStrings("1", try h.eval(got)) catch |e| {
            std.debug.print("the case: {s} in {s}\n", .{ c[0], c[1] });
            return e;
        };
    }
}

test "frame stats: an input that changes nothing gives no latency to a later frame (ztk#1344)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l -text a; pack .l; update");
    const app = h.app;
    const win = app.winOf(app.root.?).?;
    const r = app.render;
    const n0 = r.input_count;
    // The release of a key with no binding changes nothing to draw.
    const k: @import("../base/event.zig").Event = .{ .key = .{ .window = win, .keysym = 'x', .keycode = 0, .pressed = false, .repeat = false, .mods = .{}, .time_ms = 0 } };
    try h.head.queue.append(h.head.gpa, k);
    while (try app.doOneEvent(false)) {}
    // A later frame of a timer is not the frame of that input.
    _ = try h.eval(".l configure -text b; update");
    try t.expectEqual(n0, r.input_count);
}

test "label: text-decoration and an overstrike font set the lines of the text (ztk#2411)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Label.done { text-decoration: line-through; } Label.both { text-decoration: underline line-through; } Label.bad { text-decoration: wavy; }}");
    _ = try h.eval("label .a -text A; label .b -text B -font {Helvetica 12 overstrike}; label .c -text C; label .d -text D; label .e -text E");
    _ = try h.eval("ztk::class .a add done; ztk::class .c add both; ztk::class .d add bad");
    const want = [_][3]u8{ .{ 'a', 0, 1 }, .{ 'b', 0, 1 }, .{ 'c', 1, 1 }, .{ 'd', 0, 0 }, .{ 'e', 0, 0 } };
    for (want) |x| {
        var path = [_]u8{ '.', x[0] };
        const w = h.app.find(&path).?;
        h.app.ensureStyle(w);
        try t.expectEqual(x[1] == 1, w.style.text_decoration.underline);
        try t.expectEqual(x[2] == 1, w.style.text_decoration.line_through);
    }
}

// ztk#1851: Tk on Windows gives the fonts of Windows for the core fonts
// of X11 (font-4.10, winfont-2.6).
test "font: font actual gives the families of Windows with win32" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32");
    try t.expectEqualStrings("{Times New Roman} Arial {Courier New}", try h.eval("lmap f {times helvetica courier} {font actual [list -family $f] -family}"));
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("Times Helvetica Courier", try h.eval("lmap f {times helvetica courier} {font actual [list -family $f] -family}"));
}

// ztk#2387: Tk 9.1 on Windows keeps the family that the script asks for,
// takes the stock fonts by name, and has no empty font (winfont-1.1,
// winfont-1.2, winfont-2.6).
test "font: Tk 9.1 on win32 keeps the family and knows the stock fonts" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("set ::ztk::priv::windowingsystem win32");
    try t.expectEqualStrings("Arial {Courier New} {Times New Roman}", try h.eval("lmap f {arial {courier new} {times new roman}} {font actual [list -family $f] -family}"));
    try t.expectEqualStrings("{Courier New} {Courier New} {Courier New}", try h.eval("lmap f {ansifixed oemfixed systemfixed} {font actual $f -family}"));
    try t.expectEqualStrings("1", try h.eval("expr {[font actual system -family] eq [font actual TkDefaultFont -family]}"));
    try t.expectEqualStrings("1", try h.eval("catch {font actual {}}"));
    _ = try h.eval("unset ::ztk::priv::windowingsystem");
}

// ztk#1851: on win32 a widget takes the stock fonts of Windows by name
// too: a label in systemfixed is monospace (winfont-5.9).
test "font: a widget on win32 takes systemfixed as monospace" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32");
    _ = try h.eval("label .l -padx 0 -pady 0 -bd 0 -highlightthickness 0 -font systemfixed -text {0  0}; pack .l; update");
    try t.expectEqualStrings("1", try h.eval("expr {[winfo reqwidth .l] == [font measure systemfixed {0  0}]}"));
    try t.expectEqualStrings("1", try h.eval("expr {[font measure systemfixed { }] == [font measure systemfixed 0]}"));
    _ = try h.eval("destroy .l; unset ::ztk::priv::windowingsystem");
}

// ztk#1851: Tk 8.6 on Windows looks for the window of -use of a toplevel
// after it is made, and names a window that does not exist (frame-2.8).
test "toplevel: -use after the creation on win32 in Tk 8.6" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32");
    try t.expectEqualStrings("window \"0x44022\" doesn't exist", try h.evalError("toplevel .t; .t configure -use 0x44022"));
    _ = try h.eval("destroy .t; set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("can't modify -use option after widget is created", try h.evalError("toplevel .t; .t configure -use 0x44022"));
    _ = try h.eval("destroy .t; unset ::ztk::priv::windowingsystem");
}

// ztk#1851: Tk on Windows makes the box of a rectangle or an oval with no
// outline 1 pixel larger at each side (canvRect-5.1).
test "canvas: the box of a rectangle with no outline on win32" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem x11; canvas .c; pack .c; update; .c create rectangle 10 20 30 40 -tags x -width 1 -outline {}; .c coords x 20 15 10 5");
    try t.expectEqualStrings("10 5 20 15", try h.eval(".c bbox x"));
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; .c coords x 20 15 10 5");
    try t.expectEqualStrings("9 4 21 16", try h.eval(".c bbox x"));
    _ = try h.eval("destroy .c; unset ::ztk::priv::windowingsystem");
}

// ztk#2387: an empty font does not exist in Tk 9.1 on X11 (unixfont-1.1).
test "font: Tk 9.1 on x11 has no empty font" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    try t.expectEqualStrings("1 {font \"\" does not exist}", try h.eval("list [catch {font measure {} xyz} m] $m"));
}

// ztk#2387: Tk 9.1 boxes an arc by the edges of its stroke (canvas-8.1,
// canvas-8.2); Tk 8.6 keeps its own box.
test "canvas: the box of an arc in Tk 9.1 is the edge of its stroke" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const script =
        \\canvas .c
        \\.c create arc -100 10 100 210 -start 10 -extent 50 -style arc -tags a1
        \\.c create arc 300 10 500 210 -start 10 -extent 50 -style pieslice -tags a3
        \\.c create arc 0 100 0 100 -height 100 -style arc -outline blue -tags a5
        \\list [.c bbox a1] [.c bbox a3] [.c bbox a5]
    ;
    try h.it.setTclVersion(.v9_1);
    try t.expectEqualStrings("{48 21 100 94} {398 21 500 112} {-2 98 2 102}", try h.eval(script));
}

// ztk#2387: Tk 9.1 on Windows has the attribute -appearance, and winfo
// isdark follows it.
test "wm: Tk 9.1 on win32 takes -appearance and winfo isdark follows it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("set ::ztk::priv::windowingsystem win32");
    try t.expectEqualStrings("auto 0", try h.eval("list [wm attributes . -appearance] [winfo isdark .]"));
    try t.expectEqualStrings("dark 1", try h.eval("wm attributes . -appearance dark; list [wm attributes . -appearance] [winfo isdark .]"));
    try t.expectEqualStrings("1", try h.eval("string match {*-appearance*} [lindex [list [catch {wm attributes . -bogus} m] $m] 1]"));
    _ = try h.eval("unset ::ztk::priv::windowingsystem");
}

// ztk#1851: the targets of a selection on Windows have no UTF8_STRING
// (select-1.4.2).
test "selection: TARGETS has UTF8_STRING only off Windows" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f; proc give {o n} {return x}; selection handle .f give; selection own .f");
    _ = try h.eval("set ::ztk::priv::windowingsystem win32");
    try t.expectEqualStrings("0", try h.eval("expr {\"UTF8_STRING\" in [selection get TARGETS]}"));
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("1", try h.eval("expr {\"UTF8_STRING\" in [selection get TARGETS]}"));
    _ = try h.eval("unset ::ztk::priv::windowingsystem");
}

// ztk#1851: Tk on Windows gives Symbol the suffix of its style in
// PostScript (font-21.60).
test "postscript: Symbol takes a style suffix with win32" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c; .c create text 0 0 -anchor nw -text x -font {symbol 12 bold italic}; update");
    _ = try h.eval("set ::ztk::priv::windowingsystem win32");
    try t.expectEqualStrings("1", try h.eval("string match *Symbol-BoldItalic* [.c postscript]"));
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("0", try h.eval("string match *Symbol-BoldItalic* [.c postscript]"));
    _ = try h.eval("unset ::ztk::priv::windowingsystem");
}

// ztk#1851: Tk on Windows gives the geometry of an iconic window from
// before a change until the window comes back (winWm-2.4).
test "wm: an iconic window keeps its old geometry with win32" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; toplevel .t; wm geometry .t 150x50+10+10; update; wm iconify .t; update; wm geometry .t 200x50+10+10; update");
    try t.expectEqualStrings("150x50+10+10", try h.eval("wm geometry .t"));
    try t.expectEqualStrings("200x50+10+10", try h.eval("wm deiconify .t; update; wm geometry .t"));
    _ = try h.eval("unset ::ztk::priv::windowingsystem");
}

// ztk#699: a word that is not an integer gives the code of Tcl 8.6, as
// in wish 8.6.16.
test "wm: aspect, grid, and iconposition give TCL VALUE INTEGER" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("toplevel .t");
    for ([_][]const u8{ "wm aspect .t x 1 1 1", "wm grid .t 1 x 1 1", "wm iconposition .t x 1" }) |s| {
        const r = try h.eval(try std.fmt.allocPrint(h.it.alloc(), "list [catch {{{s}}} m o] [dict get $o -errorcode]", .{s}));
        try t.expectEqualStrings("1 {TCL VALUE INTEGER}", r);
    }
}

test "tk inactive: the milliseconds since the last input, and reset (ztk#2445)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("tk inactive reset");
    const n = try std.fmt.parseInt(i64, try h.eval("tk inactive"), 10);
    try std.testing.expect(n >= 0 and n < 1000);
    h.head.pointerMove(h.win, 5, 5);
    try h.update();
    const m = try std.fmt.parseInt(i64, try h.eval("tk inactive"), 10);
    try std.testing.expect(m >= 0 and m < 1000);
}

test "tk inactive: -1 in a safe interpreter, as Tk gives (ztk#2450)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.interp) | @backingInt(ztcl.interp.Capability.package));
    try std.testing.expectEqualStrings("-1", try h.eval("safe::interpCreate kid; safe::loadTk kid; set r [kid eval {tk inactive}]; safe::interpDelete kid; set r"));
}

test "wm: iconify of an embedded toplevel with win32 names the container, quoted in Tcl 9 (#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; toplevel .t; frame .t.f -container 1; pack .t.f; update; toplevel .t2 -use [winfo id .t.f]");
    try t.expectEqualStrings("can't iconify .t2: the container does not support the request", try h.evalError("wm iconify .t2"));
    try h.it.setTclVersion(.v9_1);
    try t.expectEqualStrings("can't iconify \".t2\": the container does not support the request", try h.evalError("wm iconify .t2"));
    // The other systems give the words of Tk on X11.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("can't iconify \".t2\": it is an embedded window", try h.evalError("wm iconify .t2"));
}

test "wm: lower of a new toplevel with win32 maps it at once, as Tk on Windows (#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; update; toplevel .t; lower .t");
    try t.expectEqualStrings(".t .", try h.eval("wm stackorder ."));
    try t.expectEqualStrings("1", try h.eval("winfo ismapped .t"));
    // With x11, the window waits for the event loop.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11; toplevel .u; lower .u");
    try t.expectEqualStrings("0", try h.eval("winfo ismapped .u"));
}

test "wm: -topmost of a new toplevel leaves its size as it was (#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; update; toplevel .t; set w [winfo width .t]; wm attributes .t -topmost 1");
    try t.expectEqualStrings("1", try h.eval("expr {[winfo width .t] == $w}"));
}

test "wm: a <Configure> binding that destroys a new toplevel at its lower with win32 (#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; toplevel .a; update; raise .");
    const before = try h.it.alloc().dupe(u8, try h.eval("wm stackorder ."));
    _ = try h.eval("toplevel .t; bind .t <Configure> {destroy .t}; lower .t; update");
    try t.expectEqualStrings("0", try h.eval("winfo exists .t"));
    // The dead window moves no other one in the stacking order.
    try t.expectEqualStrings(before, try h.eval("wm stackorder ."));
}

test "wm: a lower with win32 in update idletasks keeps the held Map of another toplevel (#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; update; set ::m {}; toplevel .a; bind .a <Map> {lappend ::m %W}; bind .a <Configure> {if {![winfo exists .b]} {toplevel .b; lower .b}}; update idletasks; update");
    try t.expectEqualStrings("1", try h.eval("expr {\".a\" in $::m}"));
}

test "wm: geometry of a new toplevel gives the position of the script (#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    for ([_][]const u8{ "x11", "win32" }) |ws| {
        _ = try h.eval(try std.fmt.allocPrint(h.it.alloc(), "set ::ztk::priv::windowingsystem {s}; destroy .t .u", .{ws}));
        try t.expectEqualStrings("1x1+300+200", try h.eval("toplevel .t; wm geometry .t +300+200; wm geometry .t"));
        try t.expectEqualStrings("1x1+300+200", try h.eval("wm geometry .t {}; wm geometry .t"));
        try t.expectEqualStrings("1x1+0+0", try h.eval("toplevel .u; wm geometry .u"));
    }
}

test "toplevel configure -use {} with win32 in Tcl 9 is no error, as in wish 9.1 (#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; toplevel .t");
    try t.expectEqualStrings("", try h.eval(".t configure -use {}"));
}

test "wm: -fullscreen with win32 gives the new size at once when mapped, and keeps it when not (#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; toplevel .u; set w [winfo width .u]; wm attributes .u -fullscreen 1");
    try t.expectEqualStrings("1", try h.eval("expr {[winfo width .u] == $w}"));
    // A backend that resizes the window at once, as the one of Windows:
    // the size of its window is new before the resize event comes.
    _ = try h.eval("toplevel .t; wm geometry .t 200x100; update");
    const win = h.app.winOf(h.app.find(".t").?).?;
    win.size = .{ .w = 640, .h = 480 };
    _ = try h.eval("wm attributes .t -fullscreen 1");
    try t.expectEqualStrings("640 480", try h.eval("list [winfo width .t] [winfo height .t]"));
    // A change of -topmost leaves the size to the resize event.
    win.size = .{ .w = 300, .h = 200 };
    _ = try h.eval("wm attributes .t -topmost 1");
    try t.expectEqualStrings("640", try h.eval("winfo width .t"));
}

test "toplevel -use with win32 in Tcl 9 gives the messages of wish 9.1 on Windows (#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; frame .c");
    try t.expectEqualStrings("{the window to use is not a Tk container} {TK EMBED CONTAINER}", try h.eval("catch {toplevel .e -use [winfo id .c]} m o; list $m [dict get $o -errorcode]"));
    _ = try h.eval("toplevel .t");
    try t.expectEqualStrings("{window \"0x44022\" does not exist} {TK EMBED EXIST}", try h.eval("catch {.t configure -use 0x44022} m o; list $m [dict get $o -errorcode]"));
    try t.expectEqualStrings("the window to use is not a Tk container", try h.evalError(".t configure -use [winfo id .c]"));
    // A container keeps the error of an option that only creation sets.
    _ = try h.eval("frame .k -container 1");
    try t.expectEqualStrings("can't modify -use option after widget is created", try h.evalError(".t configure -use [winfo id .k]"));
}
