//! Tests of the visible focus (ztk#2525): each way a widget gets the
//! focus gives the state `:focus-visible` or not, and in each look the
//! outer edge of a widget and its text stay on their pixels through
//! hover, press, release, and a focus from the pointer. Only the ring of
//! a focus from the keyboard goes outside, at its full size from its
//! first frame. With `ZTK_RING_OUT=DIR` the pixel test also runs at the
//! scales 1.25 and 1.5, and writes the picture of each step into DIR.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const testing_h = @import("../testing.zig");
const png = @import("../base/png.zig");
const Harness = testing_h.Harness;
const t = std.testing;

fn visible(h: *Harness, path: []const u8) bool {
    return h.app.find(path).?.state.focus_visible;
}

fn focused(h: *Harness, path: []const u8) bool {
    return h.app.find(path).?.state.focus;
}

fn clickOn(h: *Harness, path: []const u8) !void {
    const w = h.app.find(path).?;
    const o = @import("../dispatch.zig").rootOrigin(w);
    h.head.click(h.win, @floatFromInt(o.x + @divTrunc(w.geom.w, 2)), @floatFromInt(o.y + @divTrunc(w.geom.h, 2)));
    try h.update();
}

fn press(h: *Harness, name: []const u8) !void {
    try h.head.press(h.win, name);
    try h.update();
}

test "focus visible: the pointer gives a focus that does not show, the keyboard one that shows" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::button .a -text A; ttk::button .b -text B; ttk::checkbutton .c -text C; entry .e; ttk::combobox .r -values {x y} -state readonly; pack .a .b .c .e .r; update");
    // With no input yet, a focus of a script shows.
    _ = try h.eval("focus .a; update");
    try t.expect(visible(&h, ".a"));
    try clickOn(&h, ".b");
    try t.expect(focused(&h, ".b") and !visible(&h, ".b") and !visible(&h, ".a"));
    // A script keeps the state of the last input.
    _ = try h.eval("focus .c; update");
    try t.expect(focused(&h, ".c") and !visible(&h, ".c"));
    // A modifier alone and a shortcut leave it hidden. A key shows it.
    try press(&h, "Shift_L");
    h.head.setMods(.{ .control = true });
    try press(&h, "s");
    h.head.setMods(.{});
    try t.expect(!visible(&h, ".c"));
    try press(&h, "F5");
    try t.expect(visible(&h, ".c"));
    // Tab, in both directions.
    try clickOn(&h, ".a");
    try t.expect(!visible(&h, ".a"));
    try press(&h, "Tab");
    try t.expect(focused(&h, ".b") and visible(&h, ".b") and !visible(&h, ".a"));
    h.head.setMods(.{ .shift = true });
    try press(&h, "Tab");
    h.head.setMods(.{});
    try t.expect(focused(&h, ".a") and visible(&h, ".a"));
    // A click on the widget with the ring hides the ring.
    try clickOn(&h, ".a");
    try t.expect(focused(&h, ".a") and !visible(&h, ".a"));
    // A widget for typed text shows its focus for a click too. A readonly
    // combobox is a button.
    try clickOn(&h, ".e");
    try t.expect(visible(&h, ".e"));
    _ = try h.eval("focus .r; update");
    try t.expect(focused(&h, ".r") and !visible(&h, ".r"));
    _ = try h.eval("focus .a; .r configure -state normal; focus .r; update");
    try t.expect(visible(&h, ".r"));
}

test "focus visible: a mnemonic, the arrows of a group, a tap, and the window" {
    var h: Harness = undefined;
    try h.initTouch();
    defer h.deinit();
    _ = try h.eval("ttk::button .a -text A; ttk::radiobutton .r1 -text 1 -variable v -value 1; ttk::radiobutton .r2 -text 2 -variable v -value 2; pack .a .r1 .r2; bind . <Alt-Key-a> {focus .a}; bind .r1 <Down> {focus .r2}; update");
    // A click on a radio button keeps the focus where it is (ztk#2442).
    try clickOn(&h, ".r1");
    _ = try h.eval("focus .r1; update");
    try t.expect(focused(&h, ".r1") and !visible(&h, ".r1"));
    h.head.setMods(.{ .mod1 = true });
    try press(&h, "a");
    h.head.setMods(.{});
    try t.expect(focused(&h, ".a") and visible(&h, ".a"));
    try clickOn(&h, ".r1");
    _ = try h.eval("focus .r1; update");
    try press(&h, "Down");
    try t.expect(focused(&h, ".r2") and visible(&h, ".r2"));
    // The window loses the keyboard and gets it back: the ring is as before.
    h.head.setFocused(h.win, false);
    try h.update();
    try t.expect(!visible(&h, ".r2"));
    h.head.setFocused(h.win, true);
    try h.update();
    try t.expect(visible(&h, ".r2"));
    // A tap of a finger.
    const o = @import("../dispatch.zig").rootOrigin(h.app.find(".a").?);
    h.head.touch(h.win, 1, .began, @floatFromInt(o.x + 10), @floatFromInt(o.y + 10));
    h.head.touch(h.win, 1, .ended, @floatFromInt(o.x + 10), @floatFromInt(o.y + 10));
    try h.update();
    try t.expect(focused(&h, ".a") and !visible(&h, ".a"));
}

test "focus visible: event generate counts as an input, but not in a binding of an input" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::button .a -text A -command {event generate .a <Key-1>}; ttk::button .b -text B; pack .a .b; update");
    _ = try h.eval("event generate .b <Button-1> -x 5 -y 5; event generate .b <ButtonRelease-1> -x 5 -y 5; focus .b; update");
    try t.expect(focused(&h, ".b") and !visible(&h, ".b"));
    _ = try h.eval("event generate .b <Key-Tab>; update");
    try t.expect(focused(&h, ".a") and visible(&h, ".a"));
    try clickOn(&h, ".a");
    try t.expect(focused(&h, ".a") and !visible(&h, ".a"));
}

test "focus visible: :focus keeps its meaning in the sheet of an app, and state focus shows the ring" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {Button:focus { color: #010203; } Button:focus-visible { background-color: #040506; }}
        \\ttk::button .a -text A; ttk::button .b -text B; pack .a .b; update
    );
    try clickOn(&h, ".a");
    // The pointer is on .a, so its hover and its focus count.
    const a = h.app.find(".a").?;
    h.app.ensureStyle(a);
    try t.expectEqual(@as(u8, 1), a.style.color.r);
    try t.expect(a.style.background.r != 4);
    try press(&h, "F5");
    h.app.ensureStyle(a);
    try t.expectEqual(@as(u8, 1), a.style.color.r);
    try t.expectEqual(@as(u8, 4), a.style.background.r);
    // The ttk state `focus` of a script shows the ring, and another state
    // keeps it as it is.
    try clickOn(&h, ".a");
    _ = try h.eval(".b state focus");
    try t.expect(visible(&h, ".b"));
    _ = try h.eval(".a state pressed; .b state !focus");
    try t.expect(!visible(&h, ".a") and !visible(&h, ".b"));
}

test "focus visible: a change of readonly shows or hides the focus" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::combobox .c -state readonly -values {a b}; wm geometry . 300x200; pack .c; update");
    h.head.click(h.win, 5, 190);
    try h.update();
    _ = try h.eval("focus .c; update");
    const w = h.app.find(".c").?;
    try t.expect(w.state.focus and !w.state.focus_visible);
    // A field for typed text shows its focus after a click too.
    _ = try h.eval(".c configure -state normal");
    try t.expect(w.state.focus_visible);
    _ = try h.eval(".c state readonly");
    try t.expect(!w.state.focus_visible);
    _ = try h.eval(".c state !readonly");
    try t.expect(w.state.focus_visible);
    // A script that gives both states shows the ring.
    _ = try h.eval("ttk::combobox .d; pack .d; update; .d state {focus readonly}");
    try t.expect(visible(&h, ".d"));
}

test "focus visible: the grip of a column has the color of the focus" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style theme modern
        \\ztk::style add {Treeview:focus-visible { outline-color: #0a141e; }}
        \\ttk::treeview .t -columns {a b} -show headings -height 3; pack .t
        \\.t column a -width 90; .t column b -width 90; update
    );
    // The border between the two headings, from left to right.
    const at = try h.eval("set x 60; while {[.t identify region $x 8] ne {separator}} {incr x; if {$x > 200} {error none}}; list [expr {[winfo rootx .t] - [winfo rootx .] + $x}] [expr {[winfo rooty .t] - [winfo rooty .] + 8}]");
    var it = std.mem.tokenizeScalar(u8, at, ' ');
    const x = try std.fmt.parseInt(i32, it.next().?, 10);
    const y = try std.fmt.parseInt(i32, it.next().?, 10);
    h.head.pointerMove(h.win, @floatFromInt(x), @floatFromInt(y));
    try h.update();
    var n: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.rect[2] == 2 and q.fill[3] == 1 and q.fill[0] < q.fill[1] and q.fill[1] < q.fill[2] and q.fill[2] < 0.13) n += 1;
    }
    try t.expectEqual(@as(usize, 2), n);
}

test "focus visible: a color of the focus that comes from the parent" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style theme modern
        \\ztk::style add {Frame { color: #0a141e; } TButton { color: inherit; } TButton:focus-visible { outline-color: currentcolor; }}
        \\frame .f; ttk::button .f.b -text B; pack .f .f.b; update
    );
    const c = @import("../paint.zig").focusColor(h.app.find(".f.b").?);
    try t.expectEqual([3]u8{ 0x0a, 0x14, 0x1e }, [3]u8{ c.r, c.g, c.b });
}

test "focus visible: a fade from transparent keeps the color" {
    const anim = @import("../anim.zig");
    const blue: @import("../base/geom.zig").Color = .{ .r = 10, .g = 20, .b = 250 };
    const m = anim.lerpColor(.{ .r = 0, .g = 0, .b = 0, .a = 0 }, blue, 0.5);
    try t.expectEqual([4]u8{ 10, 20, 250, 128 }, .{ m.r, m.g, m.b, m.a });
}

// ---- the pixels ----

const script =
    \\wm geometry . 860x560
    \\ttk::button .a -text "Save file"
    \\ttk::button .p -text "Send" -default active
    \\ttk::button .d -text "Delete" -style danger.TButton
    \\button .c -text "Classic"
    \\ttk::menubutton .m -text "More"
    \\ttk::entry .e -width 12; .e insert 0 hello
    \\ttk::spinbox .s -from 0 -to 99 -width 6; .s set 12
    \\ttk::combobox .b -values {apple pear} -width 10; .b set apple
    \\ttk::combobox .r -values {apple pear} -width 10 -state readonly; .r set pear
    \\ttk::checkbutton .k -text "Check"
    \\ttk::radiobutton .o -text "Radio" -variable rv -value 1
    \\ttk::scale .l -from 0 -to 100 -length 120; .l set 50
    \\ttk::notebook .n -width 150 -height 40
    \\.n add [ttk::frame .n.x] -text One; .n add [ttk::frame .n.y] -text Two
    \\ttk::treeview .t -columns q -height 3; .t column #0 -width 80; .t column q -width 60
    \\.t heading #0 -text Name; .t heading q -text Size
    \\.t insert {} end -text ztk -values 12; .t insert {} end -text ztcl -values 9
    \\listbox .x -height 3 -width 12; .x insert end Inbox Drafts
    \\text .y -height 3 -width 16; .y insert end "Notes"
    \\grid .a .p .d .c -padx 16 -pady 16
    \\grid .m .e .s .b -padx 16 -pady 16
    \\grid .r .k .o .l -padx 16 -pady 16
    \\grid .n .t .x .y -padx 16 -pady 16
    \\update
;

const Look = struct {
    name: []const u8,
    /// The native look of the backend, for the modern sheet of a platform.
    native: ?[]const u8 = null,
    /// `ttk::style theme use`, for a theme of Tk.
    ttk: bool = false,
};

const looks = [_]Look{
    .{ .name = "ember" },
    .{ .name = "modern" },
    .{ .name = "modern", .native = "macos" },
    .{ .name = "modern", .native = "windows" },
    .{ .name = "pixel" },
    .{ .name = "mono" },
    .{ .name = "phosphor" },
    .{ .name = "blueprint" },
    .{ .name = "deck" },
    .{ .name = "classic" },
    .{ .name = "default", .ttk = true },
    .{ .name = "alt", .ttk = true },
    .{ .name = "clam", .ttk = true },
};

const Part = struct { path: []const u8, label: []const u8, x: i32 = -1, y: i32 = -1, press: bool = true };
/// The widgets, with the point of the press. A press on a menu button or a
/// combobox posts its list, so a script gives them the focus after a click
/// on the window.
const parts = [_]Part{
    .{ .path = ".a", .label = "button" },
    .{ .path = ".p", .label = "primary" },
    .{ .path = ".d", .label = "danger" },
    .{ .path = ".c", .label = "classic" },
    .{ .path = ".m", .label = "menubutton", .press = false },
    .{ .path = ".e", .label = "entry", .x = 14 },
    .{ .path = ".s", .label = "spinbox", .x = 14 },
    .{ .path = ".b", .label = "combobox", .press = false },
    .{ .path = ".r", .label = "readonly", .press = false },
    .{ .path = ".k", .label = "checkbutton" },
    .{ .path = ".o", .label = "radiobutton" },
    .{ .path = ".l", .label = "scale" },
    .{ .path = ".n", .label = "tab", .x = 24, .y = 12 },
    .{ .path = ".t", .label = "treeview", .x = 40, .y = 42 },
    .{ .path = ".x", .label = "listbox", .x = 40, .y = 14 },
    .{ .path = ".y", .label = "text", .x = 60, .y = 14 },
};

/// Device pixels: the box that differs from the window background, and a
/// hash of the places of the glyphs.
const Shape = struct { x0: i32, y0: i32, x1: i32, y1: i32, text: u64 };

/// The shape, and a hash of the pixels.
const Shot = struct { shape: Shape, pixels: u64 };

const Bench = struct {
    h: *Harness,
    name: []const u8,
    scale: f32,
    out: ?[]const u8,
    log: *std.ArrayListUnmanaged(u8),

    fn settle(b: *Bench) !void {
        // The longest transition of the looks has 320 ms.
        try b.h.update();
        b.h.head.advance(600);
        try b.h.update();
    }

    fn step(b: *Bench, ms: i64) !void {
        try b.h.update();
        b.h.head.advance(ms);
        try b.h.update();
    }

    fn region(b: *Bench, p: Part) [4]i32 {
        const w = b.h.app.find(p.path).?;
        const o = @import("../dispatch.zig").rootOrigin(w);
        const pad = 12;
        const f = struct {
            fn f(v: i32, s: f32) i32 {
                return @intFromFloat(@round(@as(f32, @floatFromInt(v)) * s));
            }
        }.f;
        const img = b.h.head.image(b.h.win).?;
        return .{
            @max(f(o.x - pad, b.scale), 0),
            @max(f(o.y - pad, b.scale), 0),
            @min(f(o.x + w.geom.w + pad, b.scale), @as(i32, @intCast(img.width))),
            @min(f(o.y + w.geom.h + pad, b.scale), @as(i32, @intCast(img.height))),
        };
    }

    fn shot(b: *Bench, p: Part, phase: []const u8) !Shot {
        const img = b.h.head.image(b.h.win).?;
        const r = b.region(p);
        var s: Shape = .{ .x0 = 1 << 20, .y0 = 1 << 20, .x1 = -1, .y1 = -1, .text = 0 };
        const w: usize = @intCast(img.width);
        // The background: a pixel of the gap between the widgets.
        const bg = img.pixels[(@as(usize, @intCast(r[1])) * w + @as(usize, @intCast(r[0]))) * 4 ..][0..4];
        var y = r[1];
        while (y < r[3]) : (y += 1) {
            var x = r[0];
            while (x < r[2]) : (x += 1) {
                const px = img.pixels[(@as(usize, @intCast(y)) * w + @as(usize, @intCast(x))) * 4 ..][0..4];
                var d: u8 = 0;
                for (0..3) |k| d = @max(d, if (px[k] > bg[k]) px[k] - bg[k] else bg[k] - px[k]);
                if (d <= 2) continue;
                s.x0 = @min(s.x0, x);
                s.y0 = @min(s.y0, y);
                s.x1 = @max(s.x1, x);
                s.y1 = @max(s.y1, y);
            }
        }
        var hash = std.hash.Wyhash.init(0);
        var glyphs: usize = 0;
        for (b.h.app.lastScene().quads.items) |q| {
            if (q.kind != @backingInt(@import("../scene.zig").Kind.glyph)) continue;
            const cx = q.rect[0] + q.rect[2] / 2;
            const cy = q.rect[1] + q.rect[3] / 2;
            if (cx < @as(f32, @floatFromInt(r[0])) or cx > @as(f32, @floatFromInt(r[2])) or cy < @as(f32, @floatFromInt(r[1])) or cy > @as(f32, @floatFromInt(r[3]))) continue;
            glyphs += 1;
            hash.update(std.mem.asBytes(&q.rect));
        }
        s.text = hash.final();
        // The scale is the one widget with no text.
        if (!std.mem.eql(u8, p.label, "scale")) try t.expect(glyphs > 0);
        if (b.out) |dir| if (b.scale == 2) {
            const cw: usize = @intCast(r[2] - r[0]);
            const ch: usize = @intCast(r[3] - r[1]);
            const px = try t.allocator.alloc(u8, cw * ch * 4);
            defer t.allocator.free(px);
            for (0..ch) |j| @memcpy(px[j * cw * 4 ..][0 .. cw * 4], img.pixels[((@as(usize, @intCast(r[1])) + j) * w + @as(usize, @intCast(r[0]))) * 4 ..][0 .. cw * 4]);
            const bytes = try png.encode(t.allocator, .{ .width = @intCast(cw), .height = @intCast(ch), .pixels = px });
            defer t.allocator.free(bytes);
            var buf: [512]u8 = undefined;
            const path = try std.fmt.bufPrint(&buf, "{s}/{s}-{s}-{s}.png", .{ dir, b.name, p.label, phase });
            try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = path, .data = bytes });
        };
        var ph = std.hash.Wyhash.init(0);
        y = r[1];
        while (y < r[3]) : (y += 1) ph.update(img.pixels[(@as(usize, @intCast(y)) * w + @as(usize, @intCast(r[0]))) * 4 ..][0 .. @as(usize, @intCast(r[2] - r[0])) * 4]);
        return .{ .shape = s, .pixels = ph.final() };
    }

    /// Compares a step with the widget at rest.
    fn check(b: *Bench, p: Part, phase: []const u8, was: Shot, is: Shot) !void {
        const rest = was.shape;
        const now = is.shape;
        if (std.meta.eql(rest, now)) return;
        try b.log.print(t.allocator, "{s}@{d} {s} {s}: edge {d} {d} {d} {d}{s}\n", .{ b.name, b.scale, p.label, phase, rest.x0 - now.x0, rest.y0 - now.y0, now.x1 - rest.x1, now.y1 - rest.y1, if (rest.text != now.text) ", text moved" else "" });
    }

    fn rings(p: Part) bool {
        for ([_][]const u8{ "button", "primary", "danger", "classic", "menubutton", "checkbutton", "radiobutton", "scale", "tab" }) |n| if (std.mem.eql(u8, n, p.label)) return true;
        return false;
    }

    fn run(b: *Bench, p: Part) !void {
        const h = b.h;
        const w = h.app.find(p.path).?;
        const o = @import("../dispatch.zig").rootOrigin(w);
        const x: f32 = @floatFromInt(o.x + (if (p.x >= 0) p.x else @divTrunc(w.geom.w, 2)));
        const y: f32 = @floatFromInt(o.y + (if (p.y >= 0) p.y else @divTrunc(w.geom.h, 2)));
        h.head.click(h.win, 2, 2);
        _ = try h.eval("focus .");
        try b.settle();
        const rest = try b.shot(p, "rest");
        h.head.pointerMove(h.win, x, y);
        try b.step(40);
        try b.check(p, "hover 40 ms", rest, try b.shot(p, "hover40"));
        try b.settle();
        try b.check(p, "hover", rest, try b.shot(p, "hover"));
        if (p.press) {
            h.head.pointerButton(h.win, 1, true);
            try b.step(40);
            try b.check(p, "press 40 ms", rest, try b.shot(p, "press40"));
            try b.settle();
            try b.check(p, "press", rest, try b.shot(p, "press"));
            h.head.pointerButton(h.win, 1, false);
        }
        var buf: [64]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "focus {s}", .{p.path}));
        try b.step(40);
        try b.check(p, "pointer focus 40 ms", rest, try b.shot(p, "click40"));
        try b.settle();
        try b.check(p, "pointer focus", rest, try b.shot(p, "click"));
        h.head.pointerMove(h.win, 2, 2);
        try b.settle();
        const left = try b.shot(p, "leave");
        try b.check(p, "leave", rest, left);
        // The keyboard. The ring has its size from its first frame.
        _ = try h.eval("focus .");
        try b.settle();
        try h.head.press(h.win, "F5");
        _ = try h.eval(try std.fmt.bufPrint(&buf, "focus {s}", .{p.path}));
        try b.step(40);
        const first = try b.shot(p, "tab40");
        try b.settle();
        const full = try b.shot(p, "tab");
        try b.check(p, "keyboard ring grows", first, full);
        // The ring of the keyboard shows, and the pointer has none.
        if (rings(p) and left.pixels == full.pixels) try b.log.print(t.allocator, "{s}@{d} {s} keyboard: no ring\n", .{ b.name, b.scale, p.label });
        if (rest.shape.text != full.shape.text) try b.check(p, "keyboard", rest, full);
        _ = try h.eval("focus .");
        h.head.click(h.win, 2, 2);
        try b.settle();
        try b.check(p, "after", rest, try b.shot(p, "after"));
    }
};

/// The steps that move an edge on purpose, by the start of their line.
fn meant(line: []const u8) bool {
    const eql = std.mem.eql;
    var it = std.mem.tokenizeAny(u8, line, "@ ");
    const look = it.next() orelse return false;
    _ = it.next();
    const part = it.next() orelse return false;
    const phase = std.mem.trimEnd(u8, it.next() orelse return false, ":");
    // The looks of Tk show each focus with a line around the widget.
    for ([_][]const u8{ "classic", "default", "alt", "clam" }) |n| if (eql(u8, look, n)) return std.mem.indexOf(u8, line, "text moved") == null;
    // AppKit shows the ring of a text field for a click. The list has no
    // border and the color of the window, so its selection is its edge.
    if (eql(u8, look, "macos")) for ([_][]const u8{ "entry", "spinbox", "combobox", "listbox" }) |n| if (eql(u8, part, n)) return std.mem.indexOf(u8, line, "text moved") == null;
    // The pressed button of Pixel loses its hard shadow of 2 px.
    if (eql(u8, look, "pixel") and eql(u8, phase, "press")) return true;
    // The knob of the modern slider has a halo during the press, and the
    // halo fades out after it.
    if (eql(u8, look, "modern") and eql(u8, part, "scale")) return eql(u8, phase, "press") or std.mem.indexOf(u8, line, "pointer focus 40 ms") != null;
    // At 1.25 the lower shadow line of a pressed button is lighter than
    // the limit of the comparison.
    return eql(u8, look, "windows") and std.mem.indexOf(u8, line, "@1.25") != null and eql(u8, phase, "press");
}

test "focus visible: the edge and the text of each widget stay on their pixels in each look" {
    var log: std.ArrayListUnmanaged(u8) = .empty;
    defer log.deinit(t.allocator);
    const out: ?[]const u8 = t.environ.getAlloc(t.allocator, "ZTK_RING_OUT") catch null;
    defer if (out) |o| t.allocator.free(o);
    const scales: []const f32 = if (out != null) &.{ 1, 1.25, 1.5, 2 } else &.{ 1, 2 };
    for (looks) |look| for (scales) |scale| {
        var h: Harness = .unset;
        h.animations = true;
        try h.initFull(null, look.native, null);
        defer h.deinit();
        h.head.setScale(h.win, scale);
        var buf: [128]u8 = undefined;
        const set = try std.fmt.bufPrint(&buf, "{s} {s}", .{ if (look.ttk) "ttk::style theme use" else "ztk::style theme", look.name });
        _ = try h.eval(set);
        try t.expectEqualStrings(look.name, try h.eval(if (look.ttk) "ttk::style theme use" else "ztk::style theme"));
        _ = try h.eval(script);
        var b: Bench = .{ .h = &h, .name = if (look.native) |n| n else look.name, .scale = scale, .out = out, .log = &log };
        for (parts) |p| try b.run(p);
    };
    var bad: usize = 0;
    var it = std.mem.tokenizeScalar(u8, log.items, '\n');
    while (it.next()) |line| if (!meant(line)) {
        bad += 1;
        std.debug.print("{s}\n", .{line});
    };
    try t.expectEqual(@as(usize, 0), bad);
}
