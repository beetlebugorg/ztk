//! Tests of a child interpreter that shows in a frame of its host
//! (guest.zig): one window and one scene, the clip, the input, the focus,
//! the images of two apps, and the end of a guest in its own event.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const App = @import("../app.zig").App;
const a11y = @import("../a11y.zig");
const childapp = @import("../childapp.zig");
const geom = @import("../base/geom.zig");
const guest = @import("../guest.zig");
const scene = @import("../scene.zig");
const t = std.testing;

/// A host of 400x300 with an entry and a frame of 200x200 at 100,50, and
/// the guest `p` in the frame.
fn start(h: *Harness) !void {
    try h.it.allow(@backingInt(ztcl.interp.Capability.interp));
    _ = try h.eval(
        \\wm geometry . 400x300
        \\frame .f -container 1 -background black
        \\place .f -x 100 -y 50 -width 200 -height 200
        \\entry .e; place .e -x 0 -y 0
        \\update
        \\interp create p
        \\p eval [list set argv [list -use [winfo id .f]]]
        \\p eval {set argc 2}
        \\load {} Tk p
        \\interp alias p host {} eval
        \\p eval {. configure -background #102030}
        \\update
    );
}

fn guestOf(h: *Harness) !*App {
    const kid = (try childapp.childOf(&h.it, &.{.{ .str = "p" }})).?;
    return @ptrCast(@alignCast(kid.user.?));
}

/// The quads of the host with the fill of `#102030`, the guest.
fn ground(h: *Harness) ?scene.Quad {
    for (h.app.render.lastFrame().scene.quads.items) |q| {
        if (@abs(q.fill[0] - 16.0 / 255.0) < 0.002 and @abs(q.fill[1] - 32.0 / 255.0) < 0.002 and @abs(q.fill[2] - 48.0 / 255.0) < 0.002) return q;
    }
    return null;
}

test "guest: the host paints the child at its container, with no window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    const g = try guestOf(&h);
    try t.expect(g.guest != null);
    try t.expect(g.window.?.guest != null);
    const q = ground(&h) orelse return error.NoGuest;
    try t.expectEqual([4]f32{ 100, 50, 200, 200 }, q.rect);
    try t.expectEqualStrings("200 200", try h.eval("p eval {list [winfo width .] [winfo height .]}"));
    // The container moves and grows, and the guest with it.
    _ = try h.eval("place .f -x 10 -y 20 -width 150 -height 120; update");
    try t.expectEqual([4]f32{ 10, 20, 150, 120 }, ground(&h).?.rect);
    try t.expectEqualStrings("150 120", try h.eval("p eval {list [winfo width .] [winfo height .]}"));
}

test "guest: a widget ends at the container" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval("p eval {frame .big -background #405060 -width 900 -height 900; place .big -x -50 -y -50}; update");
    var n: usize = 0;
    for (h.app.render.lastFrame().scene.quads.items) |q| {
        if (@abs(q.fill[0] - 64.0 / 255.0) > 0.002 or @abs(q.fill[2] - 96.0 / 255.0) > 0.002) continue;
        n += 1;
        try t.expectEqual([4]f32{ 100, 50, 200, 200 }, q.clip);
    }
    try t.expectEqual(@as(usize, 1), n);
}

test "guest: a change of the child paints the host" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    const before = h.app.frames;
    _ = try h.eval("update");
    try t.expectEqual(before, h.app.frames);
    _ = try h.eval("p eval {. configure -background #ffffff}; update");
    try t.expect(h.app.frames > before);
    try t.expect(ground(&h) == null);
}

test "guest: the pointer goes in and out, and a drag stays" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval(
        \\set ::log {}
        \\p eval {
        \\  bind . <Motion> {host lappend ::log m%x,%y}
        \\  bind . <Enter> {host lappend ::log in}
        \\  bind . <Leave> {host lappend ::log out}
        \\  bind . <ButtonPress> {host lappend ::log down%b}
        \\  bind . <ButtonRelease> {host lappend ::log up%b}
        \\  bind . <MouseWheel> {host lappend ::log wheel}
        \\}
        \\bind .f <Motion> {lappend ::log host}
        \\ztk::inject . motion 130 60
        \\ztk::inject . wheel 130 60 120
        \\ztk::inject . motion 10 280
    );
    try t.expectEqualStrings("in m30,10 wheel out", try h.eval("set ::log"));
    // A drag out of the guest stays in it to the release.
    _ = try h.eval(
        \\set ::log {}
        \\ztk::inject . motion 130 60
        \\ztk::inject . press 1 130 60
        \\ztk::inject . motion 20 280 -state 256
        \\ztk::inject . release 1 20 280 -state 256
        \\ztk::inject . motion 21 281
    );
    try t.expectEqualStrings("in m30,10 down1 m-80,230 up1 out", try h.eval("set ::log"));
}

test "guest: a drag of the host over the guest stays with the host" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval(
        \\set ::log {}
        \\p eval {bind . <Motion> {host lappend ::log guest}}
        \\bind . <B1-Motion> {lappend ::log host}
        \\ztk::inject . motion 10 280
        \\ztk::inject . press 1 10 280
        \\ztk::inject . motion 150 100 -state 256
        \\ztk::inject . release 1 150 100 -state 256
    );
    try t.expectEqualStrings("host", try h.eval("set ::log"));
}

test "guest: the keys go to the app with the focus" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval(
        \\p eval {entry .e; pack .e}
        \\update
        \\ztk::inject . press 1 200 60; ztk::inject . release 1 200 60; update
        \\ztk::inject . text abc; update
    );
    try t.expectEqualStrings("abc {} .f .e", try h.eval("list [p eval {.e get}] [.e get] [focus] [p eval focus]"));
    _ = try h.eval(
        \\ztk::inject . press 1 20 8; ztk::inject . release 1 20 8; update
        \\ztk::inject . text xyz; update
    );
    try t.expectEqualStrings("abc xyz .e {}", try h.eval("list [p eval {.e get}] [.e get] [focus] [p eval focus]"));
}

test "guest: a posted menu of the host has the pointer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval(
        \\set ::log {}
        \\p eval {bind . <ButtonPress> {host lappend ::log guest}}
        \\menu .m -tearoff 0; .m add command -label One -command {lappend ::log one}
        \\.m post [expr {[winfo rootx .] + 120}] [expr {[winfo rooty .] + 80}]; update
        \\ztk::inject . press 1 130 90; ztk::inject . release 1 130 90; update
    );
    try t.expectEqualStrings("0", try h.eval("expr {{guest} in $::log}"));
}

test "guest: two images with one name and one size do not mix" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval(
        \\image create photo i -width 8 -height 8; i put red -to 0 0 8 8
        \\label .l -image i -borderwidth 0; place .l -x 0 -y 100
        \\p eval {
        \\  image create photo i -width 8 -height 8; i put blue -to 0 0 8 8
        \\  label .l -image i -borderwidth 0; place .l -x 0 -y 0
        \\}
        \\update
        \\image create photo shot -data [ztk::snapshot .]
    );
    try t.expectEqualStrings("{255 0 0} {0 0 255}", try h.eval("list [lrange [shot get 4 104] 0 2] [lrange [shot get 104 54] 0 2]"));
}

test "guest: a snapshot of the child has no pixel of the host" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval(
        \\label .over -background red; place .over -x 120 -y 70 -width 50 -height 50; raise .over; update
        \\image create photo shot -data [p eval {ztk::snapshot .}]
    );
    try t.expectEqualStrings("200 200 {16 32 48}", try h.eval("list [image width shot] [image height shot] [lrange [shot get 30 30] 0 2]"));
    // The host still shows the guest.
    _ = try h.eval("update");
    try t.expect(ground(&h) != null);
}

test "guest: an animation of the child runs on" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    const g = try guestOf(&h);
    _ = try h.eval("p eval {canvas .c; pack .c; set n 0; proc step {} {incr ::n; .c delete all; .c create line 0 0 $::n 5; if {$::n < 5} {after 10 step}}; step}");
    _ = try h.eval("after 200 {set ::z 1}; vwait ::z");
    try t.expectEqualStrings("5", try h.eval("p eval {set n}"));
    try t.expect(g.frames >= 5);
}

test "guest: the child ends in its own event" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval(
        \\p eval {bind . <ButtonPress> {host interp delete p}}
        \\ztk::inject . motion 150 100
        \\ztk::inject . press 1 150 100
        \\ztk::inject . motion 160 110
        \\ztk::inject . release 1 160 110
        \\update
    );
    try t.expectEqual(@as(usize, 1), h.app.hub.apps.items.len);
    try t.expect(h.app.guests.over == null and h.app.guests.held == null);
}

test "guest: the container goes, and the child lives" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval("destroy .f; update; ztk::inject . motion 150 100; update");
    try t.expectEqualStrings("42", try h.eval("p eval {expr {6 * 7}}"));
    try t.expect(ground(&h) == null);
    _ = try h.eval("interp delete p; update");
}

test "guest: a screen reader finds the widgets of the guest and acts on them" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval(
        \\set ::log {}
        \\p eval {button .b -text Go -command {host set ::log go}; place .b -x 10 -y 20 -width 60 -height 30}
        \\p eval {entry .e; place .e -x 10 -y 80; focus .e}
        \\focus -force .f; update
    );
    const g = try guestOf(&h);
    var nodes: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer nodes.deinit(t.allocator);
    try a11y.collect(t.allocator, h.app.root.?, &nodes);
    const go = for (nodes.items) |n| {
        if (std.mem.eql(u8, n.name, "Go")) break n;
    } else return error.NoButton;
    try t.expectEqual(geom.Rect{ .x = 110, .y = 70, .w = 60, .h = 30 }, go.rect);
    // Both apps have an entry `.e`: each has its own id, and one has the focus.
    const mine = a11y.idFor(h.app.find(".e").?);
    const its = a11y.idFor(g.find(".e").?);
    try t.expect(mine != its);
    for (nodes.items) |n| if (n.focused) try t.expectEqual(its, n.id);
    const win = h.app.window.?;
    try t.expect(App.accessAct(h.app, win, go.id));
    try t.expectEqualStrings("go", try h.eval("set ::log"));
    try t.expect(App.accessSetValue(h.app, win, its, "42"));
    try t.expectEqualStrings("42", try h.eval("p eval {.e get}"));
    try t.expectEqualStrings("", try h.eval(".e get"));
    const v = App.accessValue(h.app, win, its, t.allocator).?;
    defer t.allocator.free(v.text);
    try t.expectEqualStrings("42", v.text);
    // The button ends its own interpreter.
    _ = try h.eval("p eval {.b configure -command {host interp delete p}}");
    try t.expect(App.accessAct(h.app, win, go.id));
    try t.expect(!App.accessAct(h.app, win, go.id));
}

test "guest: an endless loop of the guest stops at its limit, and the host goes on" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    _ = try h.eval(
        \\set ::log {}
        \\proc Over {} {lappend ::log over}
        \\p eval {button .b -text Go -command {while 1 {}}; place .b -x 10 -y 20 -width 60 -height 30}
        \\p eval {after 10 {while 1 {set x 1}}}
        \\update
        \\interp limit p commands -value [expr {[p eval {info cmdcount}] + 20000}] -command Over
        \\ztk::inject . motion 120 80; ztk::inject . press 1 120 80; ztk::inject . release 1 120 80
        \\update
    );
    try t.expect((try h.eval("set ::log")).len >= 4);
    // More units, and the timer of the guest meets its end too.
    _ = try h.eval("set ::log {}; interp limit p commands -value {}; interp limit p commands -value [expr {[p eval {info cmdcount}] + 20000}]; after 30; update");
    try t.expect((try h.eval("set ::log")).len >= 4);
    try t.expectEqualStrings("2", try h.eval("expr {1 + 1}"));
}

test "guest: a guest in a guest" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try start(&h);
    try t.expect(guest.in(h.app.find(".f").?) != null);
    _ = try h.eval(
        \\set ::log {}
        \\p eval {frame .g -container 1; place .g -x 20 -y 20 -width 50 -height 50; update; set id [winfo id .g]}
        \\interp create {p q}
        \\interp eval {p q} [list set argv [list -use [p eval {set id}]]]
        \\interp eval {p q} {set argc 2}
        \\p eval {load {} Tk q}
        \\interp alias {p q} host {} eval
        \\interp eval {p q} {. configure -background #405060; bind . <Motion> {host lappend ::log %x,%y}}
        \\update
        \\ztk::inject . motion 125 77
    );
    try t.expectEqualStrings("5,7", try h.eval("set ::log"));
    for (h.app.render.lastFrame().scene.quads.items) |q| {
        if (@abs(q.fill[0] - 64.0 / 255.0) > 0.002 or @abs(q.fill[2] - 96.0 / 255.0) > 0.002) continue;
        try t.expectEqual([4]f32{ 120, 70, 50, 50 }, q.rect);
        return;
    }
    return error.NoGuest;
}
