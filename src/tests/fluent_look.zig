//! A look at the Fluent sheet of Windows with the text of DirectWrite:
//! the controls in light and dark, written to
//! .zig-cache/fluent-look-light.png and -dark.png when ZTK_FLUENT_LOOK
//! is set. It runs on the headless backend, so no window opens.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = std.testing;
const Harness = @import("../testing.zig").Harness;
const dwrite = @import("../platform/dwrite.zig");
const png = @import("../base/png.zig");
const testing_h = @import("../testing.zig");

fn look(dark: bool, path: []const u8) !void {
    const d = dwrite.DWrite.init(t.allocator) orelse return error.SkipZigTest;
    defer d.deinit();
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = dark;

    try h.initFull(null, "windows", d.backend());
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 420x300
        \\button .b -text Button
        \\button .p -text Accent; ztk::class .p add primary
        \\button .d -text Disabled -state disabled
        \\grid .b .p .d -padx 6 -pady 8
        \\entry .e; .e insert 0 {Text box}
        \\entry .f; .f insert 0 Focused
        \\grid .e .f -padx 6 -pady 8 -columnspan 1
        \\checkbutton .c1 -text Checked; .c1 select
        \\checkbutton .c2 -text Unchecked
        \\radiobutton .r1 -text Radio -value 1 -variable v; set v 1
        \\grid .c1 .c2 .r1 -padx 6 -pady 6 -sticky w
        \\checkbutton .s -text Switch; ztk::class .s add switch; .s select
        \\scale .sc -orient horizontal -from 0 -to 100; .sc set 40
        \\grid .s .sc -padx 6 -pady 6 -sticky w
        \\focus .f
    );
    try h.update();
    const img = h.head.image(h.win).?;
    const bytes = try png.encode(t.allocator, img);
    defer t.allocator.free(bytes);
    try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = path, .data = bytes });
}

/// The rest of the controls (ztk#1077): the notebook, the group, the
/// combobox and the menubutton, the progress bar, the scroll bar, the
/// tree and the list, the separator, the spinbox, and the default
/// button.
fn lookRest(dark: bool, path: []const u8) !void {
    const d = dwrite.DWrite.init(t.allocator) orelse return error.SkipZigTest;
    defer d.deinit();
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = dark;
    try h.initFull(null, "windows", d.backend());
    defer h.deinit();
    _ = try h.eval(rest_script);
    try h.update();
    const img = h.head.image(h.win).?;
    const bytes = try png.encode(t.allocator, img);
    defer t.allocator.free(bytes);
    try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = path, .data = bytes });
}

const rest_script =
    \\wm geometry . 640x460
    \\ttk::notebook .n
    \\ttk::frame .n.a -padding 8; ttk::frame .n.b
    \\.n add .n.a -text General; .n add .n.b -text Advanced
    \\ttk::labelframe .n.a.g -text Account -padding 8
    \\ttk::combobox .n.a.g.c -values {One Two Three} -state readonly; .n.a.g.c set Two
    \\ttk::menubutton .n.a.g.m -text Options
    \\ttk::spinbox .n.a.g.s -from 0 -to 10; .n.a.g.s set 4
    \\grid .n.a.g.c .n.a.g.m .n.a.g.s -padx 4 -pady 4
    \\ttk::progressbar .n.a.g.p -value 40 -length 200
    \\grid .n.a.g.p -columnspan 3 -sticky we -padx 4 -pady 6
    \\pack .n.a.g -fill x
    \\ttk::separator .n.a.sep; pack .n.a.sep -fill x -pady 8
    \\ttk::treeview .n.a.t -height 4 -columns size -yscrollcommand {.n.a.y set}
    \\.n.a.t heading #0 -text Name; .n.a.t heading size -text Size
    \\foreach n {alpha beta gamma delta epsilon zeta} { .n.a.t insert {} end -id $n -text $n -values 1 }
    \\.n.a.t selection set beta
    \\ttk::scrollbar .n.a.y -command {.n.a.t yview}
    \\listbox .n.a.l -height 4; foreach n {red green blue} { .n.a.l insert end $n }; .n.a.l selection set 1
    \\pack .n.a.l -side right -padx 4
    \\pack .n.a.y -side right -fill y
    \\pack .n.a.t -side left -fill both -expand 1
    \\pack .n -fill both -expand 1 -padx 8 -pady 8
    \\ttk::frame .bar
    \\ttk::button .bar.ok -text OK -default active
    \\button .bar.cl -text Close -default active
    \\ttk::button .bar.no -text Cancel
    \\pack .bar.no .bar.cl .bar.ok -side right -padx 4
    \\pack .bar -fill x -padx 8 -pady 8
;

test "fluent look: the rest of the controls in light and dark" {
    if (!(t.environ.contains(t.allocator, "ZTK_FLUENT_LOOK") catch false)) return error.SkipZigTest;
    try lookRest(false, ".zig-cache/fluent-rest-light.png");
    try lookRest(true, ".zig-cache/fluent-rest-dark.png");
}

test "fluent look: the controls in light and dark" {
    if (!(t.environ.contains(t.allocator, "ZTK_FLUENT_LOOK") catch false)) return error.SkipZigTest;
    try look(false, ".zig-cache/fluent-look-light.png");
    try look(true, ".zig-cache/fluent-look-dark.png");
}

/// A small script with the form of the Login dialog of tkchat 1.600
/// (ztk#1067): a notebook with the fields of the account, two check
/// buttons, and the default button Login.
const login_script =
    \\wm geometry . 680x230
    \\ttk::notebook .nb
    \\set t [ttk::frame .nb.account -padding 6]
    \\.nb add $t -text Account
    \\.nb add [ttk::frame .nb.proxy] -text {Proxy settings}
    \\ttk::label $t.lnm -text Username
    \\ttk::entry $t.enm; $t.enm insert 0 someone
    \\ttk::label $t.ljsrv -text {Jabber server}
    \\ttk::entry $t.ejsrv; $t.ejsrv insert 0 chat.example.org
    \\ttk::label $t.lpw -text {Chat password}
    \\ttk::entry $t.epw -show *; $t.epw insert 0 secret
    \\ttk::label $t.ljres -text {Jabber resource}
    \\ttk::entry $t.ejres; $t.ejres insert 0 desk
    \\ttk::checkbutton $t.rpw -text {Remember chat password} -variable rpw; set rpw 1
    \\ttk::checkbutton $t.atc -text Auto-connect -variable atc; set atc 0
    \\grid $t.lnm $t.enm $t.ljsrv $t.ejsrv -padx 2 -pady 2 -sticky ew
    \\grid $t.lpw $t.epw $t.ljres $t.ejres -padx 2 -pady 2 -sticky ew
    \\grid $t.rpw - $t.atc - -padx 2 -pady 6 -sticky w
    \\set bf [ttk::frame .f]
    \\ttk::button $bf.ok -text Login -default active
    \\ttk::button $bf.cancel -text Cancel
    \\ttk::button $bf.quit -text Quit
    \\pack $bf.quit $bf.cancel $bf.ok -side right -padx 3 -pady 3
    \\pack $bf -side bottom -fill x
    \\pack .nb -side top -fill both -padx 6 -pady 6
;

fn loginGolden(dark: bool, name: []const u8) !void {
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = dark;
    try h.initFull(null, "windows", null);
    defer h.deinit();
    _ = try h.eval(login_script);
    try h.update();
    try testing_h.expectGolden(name, h.head.image(h.win).?, .{});
}

test "fluent look: the Login dialog of tkchat in light" {
    try loginGolden(false, "fluent-login-light");
}

test "fluent look: the Login dialog of tkchat in dark" {
    try loginGolden(true, "fluent-login-dark");
}

test "fluent look: Mica behind the windows, with clear containers and labels" {
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = false;
    try h.initFull(null, "windows", null);
    defer h.deinit();
    _ = try h.eval("toplevel .t; frame .f; ttk::frame .tf; label .l -text a; ttk::label .tl -text b; button .b -text c; ttk::entry .e; label .own -text d -bg red");
    try h.update();
    const app = h.app;
    try t.expectEqual(@as(@TypeOf(app.root.?.style.backdrop), .window), app.root.?.style.backdrop);
    try t.expectEqual(@as(@TypeOf(app.root.?.style.backdrop), .window), app.find(".t").?.style.backdrop);
    for ([_][]const u8{ ".f", ".tf", ".l", ".tl" }) |path| {
        try t.expectEqual(@as(u8, 0), app.find(path).?.style.background.a);
    }
    // A control keeps its fill, and an option of the script wins.
    try t.expect(app.find(".b").?.style.background.a > 0);
    try t.expect(app.find(".e").?.style.background.a > 0);
    try t.expectEqual(@as(u8, 255), app.find(".own").?.style.background.a);
}

test "fluent look: high contrast strokes each control with the text color" {
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = false;
    try h.initFull(null, "windows", null);
    defer h.deinit();
    _ = try h.eval("button .b -text c; ttk::entry .e; pack .b .e");
    try h.update();
    const b = h.app.find(".b").?;
    try t.expect(b.style.border_color.a < 255);
    h.head.setAppearance(h.win, .{ .dark = false, .more_contrast = true, .reads = .{ .contrast = true } });
    try h.update();
    try t.expectEqual(@as(u8, 255), b.style.border_color.a);
    try t.expectEqual(@as(u8, 0), b.style.border_color.r);
    try t.expectEqual(@as(u8, 255), b.style.color.a);
    // A dark theme of high contrast: white strokes.
    h.head.setAppearance(h.win, .{ .dark = true, .more_contrast = true, .reads = .{ .contrast = true } });
    try h.update();
    try t.expectEqual(@as(u8, 255), b.style.border_color.r);
    try t.expectEqual(@as(u8, 255), b.style.border_color.a);
}

test "fluent look: a contrast theme gives its colors to the controls" {
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = false;
    try h.initFull(null, "windows", null);
    defer h.deinit();
    _ = try h.eval("button .b -text c; ttk::entry .e; pack .b .e");
    try h.update();
    // The colors of the theme Desert.
    const desert: @import("../platform/platform.zig").Appearance.ContrastColors = .{
        .canvas = .{ .r = 0xff, .g = 0xfa, .b = 0xef },
        .canvas_text = .{ .r = 0x3d, .g = 0x3d, .b = 0x3d },
        .highlight = .{ .r = 0x90, .g = 0x39, .b = 0x09 },
        .highlight_text = .{ .r = 0xff, .g = 0xf5, .b = 0xe3 },
        .link_text = .{ .r = 0x1c, .g = 0x5e, .b = 0x75 },
        .gray_text = .{ .r = 0x67, .g = 0x67, .b = 0x67 },
        .button_face = .{ .r = 0xff, .g = 0xfa, .b = 0xef },
        .button_text = .{ .r = 0x20, .g = 0x20, .b = 0x20 },
    };
    h.head.setAppearance(h.win, .{ .dark = false, .more_contrast = true, .contrast_colors = desert, .reads = .{ .contrast = true } });
    try h.update();
    const b = h.app.find(".b").?;
    try t.expectEqual(@as(u8, 0x3d), b.style.border_color.r);
    try t.expectEqual(@as(u8, 0x3d), b.style.color.r);
    try t.expectEqual(@as(u8, 0xef), b.style.background.b);
    try t.expectEqual(@as(u8, 0xef), h.app.root.?.style.background.b);
    // Under the pointer the button takes the highlight, and a disabled
    // button does not.
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 2), @floatFromInt(b.geom.y + 2));
    try h.update();
    try t.expect(b.state.hover);
    try t.expectEqual(@as(u8, 0x90), b.style.background.r);
    try t.expectEqual(@as(u8, 0xe3), b.style.color.b);
    _ = try h.eval(".b configure -state disabled");
    try h.update();
    try t.expectEqual(@as(u8, 0xef), b.style.background.b);
    _ = try h.eval(".b configure -state normal");
    // The theme goes: the sheet of its colors goes too.
    h.head.setAppearance(h.win, .{ .dark = false, .reads = .{ .contrast = true } });
    try h.update();
    try t.expect(b.style.border_color.a < 255);
    try t.expectEqual(@as(u32, 0), h.app.contrast_sheet);
}

/// The count of pixels that differ from `bg` along a line through the
/// window: a column at x (`down`) or a row at y.
fn inkRun(h: *Harness, at: usize, down: bool, bg: [3]u8) usize {
    const img = h.head.image(h.win).?;
    const n = if (down) img.height else img.width;
    var c: usize = 0;
    for (0..n) |i| {
        const x = if (down) at else i;
        const y = if (down) i else at;
        const p = img.pixels[(y * img.width + x) * 4 ..][0..3].*;
        var d: u32 = 0;
        for (p, bg) |a, b| d += @abs(@as(i32, a) - @as(i32, b));
        if (d > 30) c += 1;
    }
    return c;
}

test "fluent look: a progress bar has a track of 1 px under a bar of 3 px (ztk#1643)" {
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = false;
    try h.initFull(null, "windows", null);
    defer h.deinit();
    _ = try h.eval(
        \\ttk::progressbar .h -value 40 -length 200
        \\ttk::progressbar .v -orient vertical -value 40 -length 100
        \\pack .h .v -pady 10
    );
    try h.update();
    const img = h.head.image(h.win).?;
    const bg = img.pixels[(1 * img.width + 1) * 4 ..][0..3].*;
    const hx: usize = @intCast(h.app.find(".h").?.rect.x);
    const vy: usize = @intCast(h.app.find(".v").?.rect.y);
    // Columns through the bar and through the track of the horizontal
    // bar, and rows through the track and the bar of the vertical one.
    try t.expectEqual(@as(usize, 3), inkRun(&h, hx + 20, true, bg));
    try t.expectEqual(@as(usize, 1), inkRun(&h, hx + 180, true, bg));
    try t.expectEqual(@as(usize, 1), inkRun(&h, vy + 10, false, bg));
    try t.expectEqual(@as(usize, 3), inkRun(&h, vy + 90, false, bg));
}
