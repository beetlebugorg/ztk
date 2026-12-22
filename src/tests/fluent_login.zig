//! The Login dialog of tkchat in the look of Windows, against its goldens,
//! with the fonts of ztk, so it runs on each system.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = std.testing;
const Harness = @import("../testing.zig").Harness;
const testing_h = @import("../testing.zig");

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
    var h: Harness = .unset;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = dark;
    try h.initFull(null, "windows", null);
    defer h.deinit();
    _ = try h.eval(login_script);
    try h.update();
    try testing_h.expectGolden(name, h.head.image(h.win).?, .{});
}

test "fluent login: the Login dialog of tkchat in light" {
    try loginGolden(false, "fluent-login-light");
}

test "fluent login: the Login dialog of tkchat in dark" {
    try loginGolden(true, "fluent-login-dark");
}
