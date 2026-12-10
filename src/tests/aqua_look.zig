//! A look at the Aqua sheet of macOS with the text of Core Text: the
//! controls in light and dark, written to .zig-cache/aqua-look-light.png
//! and -dark.png when ZTK_AQUA_LOOK is set, at the scale of 2. It runs on
//! the headless backend, so no window opens. The Login dialog of tkchat
//! 1.600 (ztk#1071) in light and dark is a golden picture: a notebook,
//! labels, entries, a check button, and the default button. So is the
//! Tree tab of the platform gallery in dark, with the strip of the tabs
//! over the pane (ztk#1304).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const t = std.testing;
const Harness = @import("../testing.zig").Harness;
const png = @import("../base/png.zig");
const testing_h = @import("../testing.zig");

/// The Login dialog of tkchat as a small script: its own grid and pack,
/// with the -padx and -pady of tkchat.
const login_script =
    \\wm geometry . 340x210
    \\set nb [ttk::notebook .nb]
    \\set a [ttk::frame $nb.a]
    \\$nb add $a -text Account
    \\$nb add [ttk::frame $nb.s] -text Server
    \\ttk::label $a.lnm -text Name:; ttk::entry $a.enm; $a.enm insert 0 ada
    \\ttk::label $a.lpw -text Password:; ttk::entry $a.epw -show *; $a.epw insert 0 secret
    \\ttk::checkbutton $a.save -text {Remember the password} -variable save; set save 1
    \\grid $a.lnm $a.enm -sticky w -padx 2 -pady 2
    \\grid $a.lpw $a.epw -sticky w -padx 2 -pady 2
    \\grid $a.save - -sticky w -padx 2 -pady 2
    \\set bf [ttk::frame .bf]
    \\ttk::button $bf.ok -text Login -default active
    \\ttk::button $bf.cancel -text Cancel
    \\pack $bf.ok $bf.cancel -side right -padx 3 -pady 3
    \\pack $bf -side bottom -fill x
    \\pack $nb -side top -fill both -expand 1 -padx 6 -pady 6
;

fn login(dark: bool, name: []const u8) !void {
    if (comptime builtin.os.tag != .macos or !@import("build_options").appkit) return error.SkipZigTest;
    const ct = @import("../platform/macos/coretext.zig");
    const c = ct.CoreText.init(t.allocator) orelse return error.SkipZigTest;
    defer c.deinit();
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = dark;
    try h.initFull(null, "macos", c.backend());
    defer h.deinit();
    h.head.setScale(h.win, 2);
    _ = try h.eval(login_script);
    try h.update();
    const img = h.head.image(h.win).?;
    if (t.environ.contains(t.allocator, "ZTK_AQUA_LOOK") catch false) {
        const bytes = try png.encode(t.allocator, img);
        defer t.allocator.free(bytes);
        const path = try std.fmt.allocPrint(t.allocator, ".zig-cache/{s}.png", .{name});
        defer t.allocator.free(path);
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = path, .data = bytes });
    }
    // The glyphs of Core Text differ a little from one version of macOS
    // to the next.
    try testing_h.expectGolden(name, img, .{ .max_level = 48, .max_fraction = 0.001 });
}

/// The other controls of ztk#1071, in the order of the window of AppKit
/// that `tools/native-ref/macos/controls.swift` shows: a pop-up button,
/// a pull-down button, a combo box, a stepper, a segmented control, a
/// progress bar, a spinner, a separator, a table with a scroller, and a
/// size grip.
const controls_script =
    \\wm geometry . 360x330
    \\ttk::menubutton .pop -text Medium -menu .pop.m; menu .pop.m -tearoff 0; .pop.m add command -label Medium
    \\ttk::menubutton .pull -text Actions -menu .pull.m; menu .pull.m -tearoff 0; .pull.m add command -label Open
    \\ttk::combobox .cb -values {Red Green Blue}; .cb set Green
    \\ttk::spinbox .sp -from 0 -to 10 -width 6; .sp set 3
    \\ttk::frame .seg; ztk::class .seg add segmented
    \\ttk::radiobutton .seg.d -text Day -value d -variable seg; ttk::radiobutton .seg.w -text Week -value w -variable seg; set seg d
    \\ztk::class .seg.d add segmented; ztk::class .seg.w add segmented
    \\pack .seg.d .seg.w -side left -fill x -expand 1
    \\ttk::progressbar .pb -value 40 -length 320
    \\ttk::progressbar .spin -mode indeterminate -length 32
    \\ttk::separator .sep -orient horizontal
    \\ttk::frame .tf
    \\ttk::treeview .tf.tv -columns size -height 4 -yscrollcommand {.tf.sb set}
    \\.tf.tv heading #0 -text Name; .tf.tv heading size -text Size
    \\foreach {n s} {Notes 12 Photos 340 Music 1200 Mail 56 Code 88 Books 7} { .tf.tv insert {} end -text $n -values $s }
    \\.tf.tv selection set [lindex [.tf.tv children {}] 1]
    \\ttk::scrollbar .tf.sb -orient vertical -command {.tf.tv yview}
    \\pack .tf.sb -side right -fill y; pack .tf.tv -side left -fill both -expand 1
    \\ttk::sizegrip .grip
    \\grid .pop .pull -padx 8 -pady 4 -sticky w
    \\grid .cb .sp -padx 8 -pady 4 -sticky w
    \\grid .seg - -padx 8 -pady 4 -sticky ew
    \\grid .pb - -padx 8 -pady 4 -sticky ew
    \\grid .spin -padx 8 -pady 4 -sticky w
    \\grid .sep - -padx 8 -pady 4 -sticky ew
    \\grid .tf - -padx 8 -pady 4 -sticky nsew
    \\place .grip -relx 1 -rely 1 -anchor se
;

fn controls(dark: bool, name: []const u8) !void {
    if (comptime builtin.os.tag != .macos or !@import("build_options").appkit) return error.SkipZigTest;
    const ct = @import("../platform/macos/coretext.zig");
    const c = ct.CoreText.init(t.allocator) orelse return error.SkipZigTest;
    defer c.deinit();
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = dark;
    try h.initFull(null, "macos", c.backend());
    defer h.deinit();
    h.head.setScale(h.win, 2);
    _ = try h.eval(controls_script);
    try h.update();
    const img = h.head.image(h.win).?;
    if (t.environ.contains(t.allocator, "ZTK_AQUA_LOOK") catch false) {
        const bytes = try png.encode(t.allocator, img);
        defer t.allocator.free(bytes);
        const path = try std.fmt.allocPrint(t.allocator, ".zig-cache/{s}.png", .{name});
        defer t.allocator.free(path);
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = path, .data = bytes });
    }
    // At most 1 pixel in 1000 more than 48 levels off: a label that
    // moves in its control differs on about 600 pixels of the 475,200
    // (0.13 %), as the labels of the segmented control did (ztk#1758).
    try testing_h.expectGolden(name, img, .{ .max_level = 48, .max_fraction = 0.001 });
}

// The cells of a segmented control: the fill of the selected segment
// stays inside its own cell, and the track runs on with no gap, for each
// segment selected in turn, at the scale of 1 and of 2, light and dark.
test "aqua look: a selected segment stays inside its cell" {
    if (comptime builtin.os.tag != .macos or !@import("build_options").appkit) return error.SkipZigTest;
    const ct = @import("../platform/macos/coretext.zig");
    const c = ct.CoreText.init(t.allocator) orelse return error.SkipZigTest;
    defer c.deinit();
    for ([_]bool{ false, true }) |dark| for ([_]f32{ 1, 2 }) |scale| for ([_][]const u8{ "d", "w" }) |sel| {
        var h: Harness = undefined;
        h.render_mode = .inline_draw;
        h.animations = false;
        h.dark = dark;
        try h.initFull(null, "macos", c.backend());
        defer h.deinit();
        h.head.setScale(h.win, scale);
        _ = try h.eval(
            \\wm geometry . 220x40
            \\ttk::frame .seg; ztk::class .seg add segmented
            \\ttk::radiobutton .seg.d -text Day -value d -variable seg
            \\ttk::radiobutton .seg.w -text Week -value w -variable seg
            \\ztk::class .seg.d add segmented; ztk::class .seg.w add segmented
            \\pack .seg.d .seg.w -side left -fill x -expand 1
            \\place .seg -x 10 -y 8 -width 200
        );
        var buf: [32]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "set seg {s}", .{sel}));
        try h.update();
        const geo = try h.eval("list [winfo x .seg.w] [winfo y .seg.w] [winfo height .seg.w] [winfo x .seg.d] [winfo width .seg.d]");
        var it = std.mem.tokenizeScalar(u8, geo, ' ');
        var v: [5]f32 = undefined;
        for (&v) |*x| x.* = try std.fmt.parseFloat(f32, it.next().?);
        // The edge between the cells, in the pixels of the image.
        const edge: usize = @intFromFloat((10 + v[0]) * scale);
        const mid: usize = @intFromFloat((8 + v[1] + v[2] / 2) * scale);
        const img = h.head.image(h.win).?;
        const px = struct {
            fn at(im: @TypeOf(img), x: usize, y: usize) [3]u8 {
                const i = (y * im.width + x) * 4;
                return im.pixels[i..][0..3].*;
            }
        }.at;
        const accent = px(img, if (std.mem.eql(u8, sel, "d")) edge - 6 else edge + 6, mid);
        const other = px(img, if (std.mem.eql(u8, sel, "d")) edge + 6 else edge - 6, mid);
        const s: usize = @intFromFloat(scale);
        // Each pixel of the other cell, up to its edge, is the track; each
        // pixel of the selected cell next to the edge is the accent.
        var x = if (std.mem.eql(u8, sel, "d")) edge else edge - 6;
        const end = if (std.mem.eql(u8, sel, "d")) edge + 6 else edge;
        while (x < end) : (x += 1) try t.expectEqual(other, px(img, x, mid));
        const in_sel = if (std.mem.eql(u8, sel, "d")) edge - s else edge;
        try t.expectEqual(accent, px(img, in_sel, mid));
        try t.expect(!std.mem.eql(u8, &accent, &other));
    };
}

test "aqua look: the other controls in light and dark" {
    try controls(false, "aqua-controls-light");
    try controls(true, "aqua-controls-dark");
}

// The Tree tab of `examples/platform-gallery.tcl` in dark: the strip
// of the tabs is the opaque fill of NSTabView, and the stroke of the
// pane does not show through it.
test "aqua look: the Tree tab of the gallery in dark" {
    if (comptime builtin.os.tag != .macos or !@import("build_options").appkit) return error.SkipZigTest;
    const ct = @import("../platform/macos/coretext.zig");
    const c = ct.CoreText.init(t.allocator) orelse return error.SkipZigTest;
    defer c.deinit();
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = true;
    try h.initFull(null, "macos", c.backend());
    defer h.deinit();
    h.head.setScale(h.win, 2);
    // With no `file`, the gallery reads no gallery.state: only argv.
    _ = try h.eval("set argv tab=tree");
    try h.loadFile("examples/platform-gallery.tcl");
    try h.update();
    const img = h.head.image(h.win).?;
    if (t.environ.contains(t.allocator, "ZTK_AQUA_LOOK") catch false) {
        const bytes = try png.encode(t.allocator, img);
        defer t.allocator.free(bytes);
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = ".zig-cache/aqua-gallery-tree-dark.png", .data = bytes });
    }
    try testing_h.expectGolden("aqua-gallery-tree-dark", img, .{ .max_level = 48, .max_fraction = 0.001 });
}

test "aqua look: the Login dialog of tkchat in light and dark" {
    try login(false, "aqua-login-light");
    try login(true, "aqua-login-dark");
}

fn look(dark: bool, path: []const u8) !void {
    if (comptime builtin.os.tag != .macos or !@import("build_options").appkit) return error.SkipZigTest;
    const ct = @import("../platform/macos/coretext.zig");
    const c = ct.CoreText.init(t.allocator) orelse return error.SkipZigTest;
    defer c.deinit();
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = dark;
    try h.initFull(null, "macos", c.backend());
    defer h.deinit();
    h.head.setScale(h.win, 2);
    _ = try h.eval(
        \\wm geometry . 420x300
        \\button .b -text Button
        \\button .p -text Default; ztk::class .p add primary
        \\button .d -text Disabled -state disabled
        \\grid .b .p .d -padx 6 -pady 8
        \\entry .e; .e insert 0 {Text field}
        \\entry .f; .f insert 0 Focused
        \\grid .e .f -padx 6 -pady 8 -columnspan 1
        \\checkbutton .c1 -text {Check box}; .c1 select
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

test "aqua look: the controls in light and dark" {
    if (!(t.environ.contains(t.allocator, "ZTK_AQUA_LOOK") catch false)) return error.SkipZigTest;
    try look(false, ".zig-cache/aqua-look-light.png");
    try look(true, ".zig-cache/aqua-look-dark.png");
}

test "aqua look: the platform sheet of macOS" {
    // The sizes of the sheet assume the system font of Core Text (a line
    // of 16 points at 13 points).
    if (comptime builtin.os.tag != .macos or !@import("build_options").appkit) return error.SkipZigTest;
    const ct = @import("../platform/macos/coretext.zig");
    const c = ct.CoreText.init(t.allocator) orelse return error.SkipZigTest;
    defer c.deinit();
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    try h.initFull(null, "macos", c.backend());
    defer h.deinit();
    _ = try h.eval("button .b -text Button; pack .b; update");
    // 24 points high, as NSButton of the regular size.
    try t.expectEqualStrings("24", try h.eval("winfo height .b"));
}
