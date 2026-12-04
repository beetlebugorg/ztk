//! A look at the Aqua sheet of macOS with the text of Core Text: the
//! controls in light and dark, written to .zig-cache/aqua-look-light.png
//! and -dark.png when ZTK_AQUA_LOOK is set, at the scale of 2. It runs on
//! the headless backend, so no window opens. The Login dialog of tkchat
//! 1.600 (ztk#1071) in light and dark is a golden picture: a notebook,
//! labels, entries, a check button, and the default button.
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
    try testing_h.expectGolden(name, img, .{ .max_level = 48, .max_fraction = 0.005 });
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
