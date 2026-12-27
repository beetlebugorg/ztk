//! Tests of `ttk::style` and the simple `ttk` widgets: the options and
//! the messages of each widget, `state` and `instate`, `style configure`
//! and `map` with `lookup`, the layouts and the elements, `theme use
//! classic` and back, and a state change through a transition of the
//! theme. The expected texts are from `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn expectAll(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
        std.debug.print("script: {s}\n", .{c[0]});
        return e;
    };
}

fn expectErrors(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| t.expectEqualStrings(c[1], try h.evalError(c[0])) catch |e| {
        std.debug.print("script: {s}\n", .{c[0]});
        return e;
    };
}

test "ttk: the options and the subcommands of each widget" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The values of X11: on Windows the cursors differ, as in Tk.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try expectAll(&h, &.{
        .{ "ttk::button .b; .b configure", "{-command command Command {} {}} {-default default Default normal normal} {-takefocus takeFocus TakeFocus ttk::takefocus ttk::takefocus} {-text text Text {} {}} {-textvariable textVariable Variable {} {}} {-underline underline Underline -1 -1} {-width width Width {} {}} {-image image Image {} {}} {-compound compound Compound {} {}} {-padding padding Pad {} {}} {-state state State normal normal} {-cursor cursor Cursor {} {}} {-style style Style {} {}} {-class {} {} {} {}}" },
        .{ "winfo class .b", "TButton" },
        .{ "ttk::checkbutton .c; .c configure -variable", "-variable variable Variable {} .c" },
        .{ "ttk::radiobutton .r; .r configure -variable", "-variable variable Variable ::selectedButton ::selectedButton" },
        .{ ".r configure -value", "-value Value Value 1 1" },
        .{ "ttk::label .l; .l configure -anchor", "-anchor anchor Anchor w w" },
        .{ ".l configure -background", "-background frameColor FrameColor {} {}" },
        .{ "ttk::frame .f; .f configure", "{-borderwidth borderWidth BorderWidth {} {}} {-padding padding Pad {} {}} {-relief relief Relief {} {}} {-width width Width 0 0} {-height height Height 0 0} {-takefocus takeFocus TakeFocus {} {}} {-cursor cursor Cursor {} {}} {-style style Style {} {}} {-class {} {} {} {}}" },
        .{ "ttk::labelframe .lf; .lf configure -labelanchor", "-labelanchor labelAnchor LabelAnchor nw nw" },
        .{ "ttk::entry .e; .e configure -cursor", "-cursor cursor Cursor {} xterm" },
        .{ ".e configure -background", "-background windowColor WindowColor {} {}" },
        .{ "ttk::separator .s; .s configure", "{-orient orient Orient horizontal horizontal} {-takefocus takeFocus TakeFocus {} {}} {-cursor cursor Cursor {} {}} {-style style Style {} {}} {-class {} {} {} {}}" },
        .{ "ttk::sizegrip .g; .g configure -cursor", "-cursor cursor Cursor {} bottom_right_corner" },
        .{ "ttk::frame .f2 -class Foo; list [winfo class .f2] [.f2 cget -class]", "Foo Foo" },
        .{ "ttk::checkbutton .c2 -variable nv; list [.c2 state] [info exists nv]", "alternate 0" },
        .{ ".c invoke; list [set .c] [.c state]", "1 selected" },
        .{ "ttk::radiobutton .r1 -variable v -value a; ttk::radiobutton .r2 -variable v -value b; .r2 invoke; list $v [.r1 state] [.r2 state]", "b {} selected" },
        .{ "ttk::entry .e2 -state readonly; .e2 insert end x; .e2 get", "" },
        .{ ".e2 configure -state normal; .e2 insert end x; .e2 get", "x" },
        .{ "info body ttk::takefocus", "expr {[$w instate !disabled] && [winfo viewable $w]}" },
    });
    try expectErrors(&h, &.{
        .{ ".b bogus", "bad command \"bogus\": must be configure, cget, invoke, instate, state, or identify" },
        .{ ".l bogus", "bad command \"bogus\": must be configure, cget, instate, state, or identify" },
        .{ ".s bogus", "bad command \"bogus\": must be configure, cget, identify, instate, or state" },
        .{ ".e bogus", "bad command \"bogus\": must be bbox, cget, configure, delete, get, icursor, identify, index, insert, instate, selection, state, validate, or xview" },
        .{ ".f configure -class Bar", "attempt to change read-only option" },
        .{ ".f configure -bogus 1", "unknown option \"-bogus\"" },
        .{ ".b configure -compound bogus", "bad compound \"bogus\": must be none, text, image, center, top, bottom, left, or right" },
        .{ ".b configure -image nope", "image \"nope\" doesn't exist" },
        .{ ".b configure -default bogus", "bad default \"bogus\": must be normal, active, or disabled" },
        .{ ".b configure -underline x", "expected integer but got \"x\"" },
        .{ ".s configure -orient bogus", "bad orient \"bogus\": must be horizontal or vertical" },
        .{ ".l configure -anchor bogus", "bad anchor \"bogus\": must be n, ne, e, se, s, sw, w, nw, or center" },
        .{ ".l configure -background bogus", "unknown color name \"bogus\"" },
        .{ ".b identify", "wrong # args: should be \".b identify ?what? x y\"" },
        .{ ".b configure -highlightthickness 1", "unknown option \"-highlightthickness\"" },
    });
}

test "tk:: has each classic widget command, as in Tk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "set n 0; foreach w {button canvas checkbutton entry frame label labelframe listbox menubutton message panedwindow radiobutton scale scrollbar spinbox text toplevel} {incr n [llength [info commands ::tk::$w]]}; set n", "17" },
        .{ "tk::text .tt -width 10 -height 2; tk::canvas .tc; tk::listbox .tl; tk::button .tb -text x; list [winfo class .tt] [winfo class .tc] [winfo class .tl] [winfo class .tb]", "Text Canvas Listbox Button" },
    });
}

test "ttk: state and instate" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "ttk::button .b -text Hello; pack .b; update; .b state", "" },
        .{ ".b state {disabled pressed}", "!disabled !pressed" },
        .{ ".b state", "disabled pressed" },
        .{ "list [.b instate disabled] [.b instate !disabled]", "1 0" },
        .{ ".b state !disabled", "disabled" },
        .{ ".b instate !disabled {set x 5}", "5" },
        .{ ".b state {user1 alternate}", "!alternate !user1" },
        .{ ".b state", "pressed alternate user1" },
        .{ ".b state {!pressed !alternate !user1}; .b configure -state disabled; .b state", "disabled" },
        .{ ".b configure -state normal; .b state", "" },
        .{ ".b state disabled; .b cget -state", "normal" },
        .{ ".b identify 200 200", "" },
        .{ ".b state {!disabled active}; .b state", "active" },
        .{ ".b state hover; .b state", "active hover" },
        .{ ".b state !hover; .b state", "active" },
        .{ ".b state hover; .b state !active; .b state", "" },
        .{ ".b state disabled", "!disabled" },
        .{ "ttk::entry .e; .e state readonly; .e insert end abc; .e get", "" },
    });
    try expectErrors(&h, &.{
        .{ ".b state bogus", "Invalid state name bogus" },
        .{ ".b instate", "wrong # args: should be \".b instate state-spec ?script?\"" },
    });
    // A state that `state` sets changes the style through the selector `:state()`.
    _ = try h.eval("ztk::style add {TButton:state(user2) { background-color: #ff0000 }}; .b state {!disabled user2}; update");
    const w = h.app.find(".b").?;
    try t.expectEqual(@as(u8, 255), w.style.background.r);
    try t.expectEqual(@as(u8, 0), w.style.background.g);
}

test "ttk: style configure, map, lookup, layout, and element" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "ttk::style theme names", "clam alt default classic ember pixel mono phosphor blueprint deck modern" },
        .{ "ttk::style theme use default; ttk::style theme use", "default" },
        .{ "list [ttk::style lookup TButton -foreground] [ttk::style lookup TButton -padding] [ttk::style lookup . -background] [ttk::style lookup TButton -foo {} dflt]", "{#000000} {3 3} #d9d9d9 dflt" },
        .{ "ttk::style lookup TButton -foreground disabled", "#a3a3a3" },
        .{ "ttk::style configure Accent.TButton -foreground red; list [ttk::style configure Accent.TButton] [ttk::style configure Accent.TButton -foreground] [ttk::style lookup Accent.TButton -foreground]", "{-foreground red} red red" },
        .{ "ttk::style map Accent.TButton -foreground {active blue disabled gray}; list [ttk::style map Accent.TButton] [ttk::style lookup Accent.TButton -foreground active]", "{-foreground {active blue disabled gray}} blue" },
        .{ "ttk::style map TButton", "-relief {{!disabled pressed} sunken}" },
        .{ "ttk::style configure TButton", "-relief raised -padding {3 3} -anchor center -width -9 -shiftrelief 1" },
        .{ "ttk::style layout TButton", "Button.border -sticky nswe -border 1 -children {Button.focus -sticky nswe -children {Button.padding -sticky nswe -children {Button.label -sticky nswe}}}" },
        .{ "ttk::style layout Accent.TButton", "Button.border -sticky nswe -border 1 -children {Button.focus -sticky nswe -children {Button.padding -sticky nswe -children {Button.label -sticky nswe}}}" },
        .{ "ttk::style layout My.TLabel {Label.label -sticky nswe}; ttk::style layout My.TLabel", "Label.label -sticky nswe" },
        .{ "ttk::style element options Button.border", "-background -borderwidth -relief" },
        .{ "ttk::style element options nope", "" },
        .{ "ttk::style element create My.thing from default; lindex [ttk::style element names] end", "My.thing" },
        .{ "ttk::style theme create t2 -parent classic -settings {ttk::style configure TLabel -foreground blue}; ttk::style theme settings t2 {set r [ttk::style configure TLabel -foreground]}; set r", "blue" },
    });
    try expectErrors(&h, &.{
        .{ "ttk::style bogus", "bad command \"bogus\": must be configure, map, lookup, layout, theme, or element" },
        .{ "ttk::style theme bogus", "bad command \"bogus\": must be create, names, settings, or use" },
        .{ "ttk::style theme use nosuch", "theme \"nosuch\" doesn't exist" },
        .{ "ttk::style configure", "wrong # args: should be \"ttk::style configure style ?-option ?value...??\"" },
        .{ "ttk::style configure TButton -foreground red -bg", "wrong # args: should be \"ttk::style configure style ?-option ?value...??\"" },
        .{ "ttk::style map", "wrong # args: should be \"ttk::style map style ?-option ?value...??\"" },
        .{ "ttk::style map TButton -foreground {active}", "State map must have an even number of elements" },
        .{ "ttk::style map TButton -foreground {bogus red}", "Invalid state name bogus" },
        .{ "ttk::style lookup", "wrong # args: should be \"ttk::style lookup style -option ?state? ?default?\"" },
        .{ "ttk::style layout", "wrong # args: should be \"ttk::style layout name ?spec?\"" },
        .{ "ttk::style layout Nope", "Layout Nope not found" },
        .{ "ttk::style element bogus", "bad command \"bogus\": must be create, names, or options" },
        .{ "ttk::style theme create default", "Theme default already exists" },
        .{ "ttk::style theme create t3 -parent nope", "theme \"nope\" doesn't exist" },
        .{ "ttk::style theme settings nope {}", "theme \"nope\" doesn't exist" },
    });
    // `configure` and `map` give rules: the type is the last part of the style and the rest are classes.
    _ = try h.eval("ttk::button .a -style Accent.TButton -text A; ttk::button .b -text B; pack .a .b; update");
    const a = h.app.find(".a").?;
    const b = h.app.find(".b").?;
    try t.expectEqual(@as(u8, 255), a.style.color.r);
    try t.expect(b.style.color.r != 255 or b.style.color.g != 0);
    _ = try h.eval(".a state disabled; update");
    try t.expect(a.style.color.r == a.style.color.b and a.style.color.r < 255);
    _ = try h.eval("ttk::style configure TButton -padding {1 2 3 4}; update");
    try t.expectEqual(@as(i32, 1), b.style.padding.left);
    try t.expectEqual(@as(i32, 2), b.style.padding.top);
    try t.expectEqual(@as(i32, 4), b.style.padding.bottom);
    // A named font in a style: the label gets the weight of the font.
    _ = try h.eval("font create StyleBold -family [font actual TkDefaultFont -family] -size 10 -weight bold; ttk::style configure Bold.TLabel -font StyleBold; ttk::label .bl -style Bold.TLabel -text x; ttk::label .pl -text x; pack .bl .pl; update");
    try t.expect(h.app.find(".bl").?.style.font.weight >= 700);
    try t.expect(h.app.find(".pl").?.style.font.weight < 700);
    // The switch style of a checkbutton.
    _ = try h.eval("ttk::checkbutton .sw -style Switch.TCheckbutton; pack .sw; update");
    try t.expect(h.app.find(".sw").?.hasClass("switch"));
}

test "ttk: theme use classic and back" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The values of X11: on Windows Tk differs.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    _ = try h.eval("ttk::button .b -text B; button .k -text K; ttk::entry .e; pack .b .k .e; update");
    const k = h.app.find(".k").?;
    const modern_bg = k.style.background;
    try t.expectEqualStrings("modern", try h.eval("ztk::style theme"));
    _ = try h.eval("ttk::style theme use classic; update");
    try t.expectEqualStrings("classic", try h.eval("ztk::style theme"));
    try t.expectEqualStrings("classic", try h.eval("ttk::style theme use"));
    try t.expectEqual(@as(u8, 0xd9), k.style.background.r);
    try t.expectEqual(@import("../style.zig").Relief.raised, k.style.relief);
    try t.expectEqual(@import("../style.zig").Relief.sunken, h.app.find(".e").?.style.relief);
    try t.expectEqualStrings("Button.highlight -sticky nswe -children {Button.border -sticky nswe -border 1 -children {Button.padding -sticky nswe -children {Button.label -sticky nswe}}}", try h.eval("ttk::style layout TButton"));
    try t.expectEqualStrings("-highlightcolor {focus black} -foreground {disabled #a3a3a3} -background {disabled #d9d9d9 active #ececec}", try h.eval("ttk::style map ."));
    _ = try h.eval("ztk::style theme modern; update");
    try t.expectEqualStrings("modern", try h.eval("ttk::style theme use"));
    try t.expect(std.meta.eql(modern_bg, k.style.background));
    try t.expectEqualStrings("bad theme \"x\": must be ember, modern, classic, pixel, mono, phosphor, blueprint, or deck", try h.evalError("ztk::style theme x"));
    try t.expectEqualStrings("ember modern classic pixel mono phosphor blueprint deck", try h.eval("ztk::style themes"));
    // A url ztk:NAME names a font file of the themes; an unknown name is a diagnostic.
    const id = try h.eval("ztk::style add {@font-face { font-family: X; src: url(ztk:none.ttf) }}");
    var cmd: [64]u8 = undefined;
    const diags = try h.eval(try std.fmt.bufPrint(&cmd, "ztk::style diagnostics {s}", .{id}));
    try t.expect(std.mem.indexOf(u8, diags, "no font file \"ztk:none.ttf\" in ztk") != null);
}

test "ttk: each theme of the list has a sheet with no diagnostics, and text with contrast in light and dark" {
    const themes = @import("../themes/themes.zig");
    const checks = @import("../checks.zig");
    for (themes.list) |th| for ([_]bool{ false, true }) |dark| {
        var h: Harness = undefined;
        h.dark = dark;
        try h.init();
        defer h.deinit();
        var cmd: [96]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&cmd, "ztk::style theme {s}", .{th.name}));
        _ = try h.eval("ttk::label .l -text L; ttk::button .b -text B; ttk::button .s -text S -default active; ttk::entry .e; ttk::checkbutton .c -text C; listbox .lb; pack .l .b .s .e .c .lb; update");
        try t.expectEqualStrings(th.name, try h.eval("ztk::style theme"));
        try t.expectEqual(@as(usize, 0), h.app.styles.diagnostics(h.app.skin_sheet).len);
        const bg = h.app.find(".").?.style.background;
        for ([_][]const u8{ ".l", ".c" }) |p| {
            const w = h.app.find(p).?;
            try t.expect(checks.contrast(w.style.color, bg) >= 4.5);
        }
        for ([_][]const u8{ ".b", ".s", ".e", ".lb" }) |p| {
            const w = h.app.find(p).?;
            try t.expect(checks.contrast(w.style.color, w.style.background) >= 4.5);
        }
    };
}

test "ttk: theme pixel: the pixel font, stepped corners, and hard shadows" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style theme pixel; ttk::button .b -text B; ttk::label .l -text L; pack .b .l; update");
    const b = h.app.find(".b").?;
    try t.expectEqual(@as(f32, 2), b.style.corner_step);
    try t.expectEqual(@as(f32, 0), b.style.shadow.?.blur);
    try t.expectEqualStrings("Press Start 2P", h.app.find(".l").?.style.font.family);
    const font = try h.app.fonts.get(.{ .family = "Press Start 2P", .size = 8 }, 1);
    try t.expect(font.face.pixel);
    // A second use of the theme reads the font file one time.
    const faces = h.app.fonts.app_faces.items.len;
    _ = try h.eval("ztk::style theme modern; ztk::style theme pixel; update");
    try t.expectEqual(faces, h.app.fonts.app_faces.items.len);
}

test "ttk: theme ember: white buttons, a green default button, a red danger button" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::button .b -text B; ttk::button .s -text S -default active; ttk::button .d -text D; ztk::class .d add danger; pack .b .s .d; update");
    const b = h.app.find(".b").?;
    const modern_bg = b.style.background;
    _ = try h.eval("ztk::style scheme light; ztk::style theme ember; update");
    try t.expectEqualStrings("ember", try h.eval("ztk::style theme"));
    try t.expectEqualStrings("ember", try h.eval("ttk::style theme use"));
    const C = @import("../base/geom.zig").Color;
    try t.expect(std.meta.eql(C{ .r = 0xff, .g = 0xff, .b = 0xff, .a = 0xff }, b.style.background));
    try t.expect(std.meta.eql(C{ .r = 0x2f, .g = 0x6b, .b = 0x3a, .a = 0xff }, h.app.find(".s").?.style.background));
    try t.expect(std.meta.eql(C{ .r = 0xb4, .g = 0x23, .b = 0x18, .a = 0xff }, h.app.find(".d").?.style.background));
    // A theme made from ember keeps the look.
    _ = try h.eval("ttk::style theme create mine -parent ember; ttk::style theme use mine; update");
    try t.expectEqualStrings("ember", try h.eval("ztk::style theme"));
    _ = try h.eval("ztk::style theme modern; update");
    try t.expectEqualStrings("modern", try h.eval("ztk::style theme"));
    try t.expect(std.meta.eql(modern_bg, b.style.background));
}

test "ttk: theme ember: a toast has its own box, and a banner has the colors of a warning" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style scheme light; ztk::style theme ember");
    _ = try h.eval("label .t -text Saved; ztk::class .t add toast; frame .banner; label .banner.l -text Note; pack .banner.l; ztk::class .banner add banner; pack .t .banner; update");
    const C = @import("../base/geom.zig").Color;
    // The rule of Ember for a plain label (a clear fill) must not reach
    // the box of a toast (Q316).
    const toast = h.app.find(".t").?.style;
    try t.expect(std.meta.eql(C{ .r = 0xf6, .g = 0xf5, .b = 0xf1, .a = 0xff }, toast.background));
    try t.expect(std.meta.eql(C{ .r = 0x1c, .g = 0x1d, .b = 0x1f, .a = 0xff }, toast.color));
    // The banner is --warn with the text of --warn-fg, not the blue of the modern sheet (Q317).
    try t.expect(std.meta.eql(C{ .r = 0xf0, .g = 0xc2, .b = 0x4b, .a = 0xff }, h.app.find(".banner").?.style.background));
    try t.expect(std.meta.eql(C{ .r = 0x1c, .g = 0x1d, .b = 0x1f, .a = 0xff }, h.app.find(".banner.l").?.style.color));
}

test "ttk: a hover moves through the transition of the theme" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("ztk::style add {TButton { background-color: #ffffff; border: 0; transition: background-color 120ms linear } TButton:hover { background-color: #000000 }}");
    _ = try h.eval("ttk::button .b -text OK; grid .b -padx 20 -pady 20; update");
    const b = h.app.find(".b").?;
    const anim = @import("../anim.zig");
    const rest = anim.shown(h.app, b).background;
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 5), @floatFromInt(b.geom.y + 5));
    try h.update();
    try t.expectEqualStrings("active hover", try h.eval(".b state"));
    h.head.advance(60);
    try h.update();
    const mid = anim.shown(h.app, b).background;
    try t.expect(mid.r > 0x60 and mid.r < 0xa0);
    // A replace during the move: the pointer leaves, and the color goes back from the shown value.
    h.head.pointerMove(h.win, 1, 1);
    try h.update();
    h.head.advance(10);
    try h.update();
    const back = anim.shown(h.app, b).background;
    try t.expect(back.r >= mid.r and back.r < 0xff);
    h.head.advance(500);
    try h.update();
    try t.expect(std.meta.eql(rest, anim.shown(h.app, b).background));
}

test "ttk: an image with -compound, and a separator and a size grip" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("image create photo dot -width 20 -height 10; dot put #ff0000 -to 0 0 20 10");
    _ = try h.eval("ttk::label .l -image dot -padding 0; ttk::label .t -text Hello -image dot -compound left -padding 0; ttk::label .x -text Hello -padding 0; pack .l .t .x; update");
    try t.expectEqualStrings("20 10", try h.eval("list [winfo reqwidth .l] [winfo reqheight .l]"));
    const tw = try std.fmt.parseInt(i32, try h.eval("winfo reqwidth .t"), 10);
    const xw = try std.fmt.parseInt(i32, try h.eval("winfo reqwidth .x"), 10);
    try t.expectEqual(xw + 24, tw);
    _ = try h.eval("ttk::separator .s; pack .s -fill x; update");
    try t.expectEqualStrings("1", try h.eval("winfo reqheight .s"));
    _ = try h.eval("ttk::sizegrip .g; pack .g -side right; update");
    try t.expectEqualStrings("16", try h.eval("winfo reqwidth .g"));
}

test "ttk: the classic paddings, the combobox margin, and the Treeview cells from the spacing scale (ztk#1091)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("button .b -text Go; label .l -text L; checkbutton .c -text C; labelframe .lf -text F; entry .e; pack .b .l .c .lf .e; update");
    const cases = [_][2][]const u8{
        // cget gives the padding of the style and the width of the focus ring.
        .{ "lmap o {-padx -pady -highlightthickness} {.b cget $o}", "12 4 2" },
        .{ "lmap o {-padx -pady -highlightthickness} {.l cget $o}", "0 0 0" },
        .{ "lmap o {-padx -pady -highlightthickness} {.c cget $o}", "2 2 2" },
        .{ "lmap o {-padx -pady -highlightthickness} {.lf cget $o}", "12 8 0" },
        .{ ".e cget -highlightthickness", "2" },
        // A value of the script wins.
        .{ ".b configure -padx 3; .b cget -padx", "3" },
        // The cells and the headings of a Treeview.
        .{ "list [ttk::style lookup Item -padding] [ttk::style lookup Heading -padding] [ttk::style lookup Treeview.Heading -padding]", "{8 4} {8 4} {8 4}" },
        .{ "ttk::treeview .t -columns a; .t insert {} end -text x; pack .t; update; set h0 [.t bbox [lindex [.t children {}] 0]]; lindex $h0 3", "25" },
        .{ "ttk::style configure Item -padding {8 10}; update; list [ttk::style lookup Item -padding] [lindex [.t bbox [lindex [.t children {}] 0]] 3]", "{8 10} 37" },
        // The combobox keeps its margin inside its window, and the arrow
        // is inside the margin.
        .{ "ttk::style lookup TCombobox -margin", "2" },
        .{ "ttk::combobox .cb; pack .cb; update; expr {[winfo reqheight .cb] - [winfo reqheight .e]}", "4" },
        .{ "list [.cb identify [expr {[winfo width .cb] - 1}] 10] [.cb identify [expr {[winfo width .cb] - 8}] 10]", "{} downarrow" },
    };
    for (cases) |c| try std.testing.expectEqualStrings(c[1], try h.eval(c[0]));
}

test "ttk: an app starts in ember" {
    var h: Harness = undefined;
    @import("../testing.zig").next_ember = true;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::button .s -text S -default active; ttk::entry .e; pack .s .e; ztk::style scheme light; focus -force .e; update");
    try t.expectEqualStrings("ember", try h.eval("ztk::style theme"));
    try t.expectEqualStrings("ember", try h.eval("ttk::style theme use"));
    const C = @import("../base/geom.zig").Color;
    try t.expect(std.meta.eql(C{ .r = 0x2f, .g = 0x6b, .b = 0x3a, .a = 0xff }, h.app.find(".s").?.style.background));
    // The focus ring of Ember is the ember accent (outline-color).
    try t.expect(std.meta.eql(C{ .r = 0xa3, .g = 0x36, .b = 0x0e, .a = 0xff }, h.app.find(".e").?.style.outline_color));
    for ([_]u32{ 1, 2, 3 }) |id| try t.expectEqual(@as(usize, 0), h.app.styles.diagnostics(id).len);
}

test "ttk::style layout: the size of a layout of the script, and its checks" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Tk's layout-1.1: borders of 1 around 10x10 images on the sides
    // left, top, and bottom (Ttk_NodeListSize).
    try expectAll(&h, &.{
        .{ "ttk::style theme use default; set b [image create photo -width 10 -height 10]; ttk::style element create block image $b; " ++
            "ttk::style layout Blocks {border -children {block} -side left border -children {block} -side top border -children {block} -side bottom}; " ++
            "ttk::style configure Blocks -borderwidth 1 -relief raised; ttk::button .b -style Blocks; pack .b; list [winfo reqwidth .b] [winfo reqheight .b]", "24 24" },
        .{ "ttk::style layout Pad {padding -side left -children {block}}; ttk::style configure Pad -padding 3; ttk::button .p -style Pad; list [winfo reqwidth .p] [winfo reqheight .p]", "16 16" },
    });
    try expectErrors(&h, &.{
        .{ "ttk::style layout Test.TEntry {Entry.field -children {}}", "Invalid -children value" },
        .{ "ttk::style layout X {a -children {b -side middle}}", "Invalid -children value" },
        .{ "ttk::style layout X {a -side middle}", "bad side \"middle\": must be left, right, top, or bottom" },
        .{ "ttk::style layout X {a -colour red}", "bad option \"-colour\": must be -side, -sticky, -expand, -border, -unit, or -children" },
        .{ "ttk::style layout X {a -sticky q}", "Bad -sticky specification q" },
        .{ "ttk::style layout X {a -expand maybe}", "expected boolean value but got \"maybe\"" },
        .{ "ttk::style layout X {a -side}", "Missing value for option -side" },
    });
}

test "ttk::labelframe: the frame manages the widget of -labelwidget" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Tk's ttk/labelframe.test, series 2 to 4 and 6.1.
    try expectAll(&h, &.{
        .{ "pack [ttk::labelframe .lf]; checkbutton .lf.cb -text abc; .lf configure -labelwidget .lf.cb; update; list [winfo ismapped .lf.cb] [winfo manager .lf.cb]", "1 labelframe" },
        .{ ".lf configure -labelwidget {}; update; list [winfo ismapped .lf.cb] [winfo manager .lf.cb]", "0 {}" },
        .{ ".lf configure -labelwidget .lf.cb; pack .lf.cb; list [winfo manager .lf.cb] [.lf cget -labelwidget]", "pack {}" },
        .{ "checkbutton .cb; .lf configure -labelwidget .cb; destroy .cb; .lf cget -labelwidget", "" },
        .{ "toplevel .t; pack [ttk::checkbutton .t.x1]; pack [ttk::labelframe .t.lf -labelwidget [ttk::label .t.lb]]; pack [ttk::checkbutton .t.x2]; winfo children .t", ".t.x1 .t.lf .t.lb .t.x2" },
    });
    try expectErrors(&h, &.{
        .{ "ttk::frame .lf.f; ttk::checkbutton .lf.f.cb; .lf configure -labelwidget .lf.f.cb", "can't add .lf.f.cb as slave of .lf" },
        .{ "toplevel .lf.top; .lf configure -labelwidget .lf.top", "can't add .lf.top as slave of .lf" },
        .{ ".lf configure -labelwidget .nosuchwindow", "bad window path name \".nosuchwindow\"" },
    });
}

test "ttk themes: default, clam, and alt have the geometry of Tk, and an app starts in ember" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The harness starts in `modern`; the program starts in Ember
    // (`App.init` with `.ember`).
    try t.expectEqualStrings("modern", try h.eval("ttk::style theme use"));
    // Tk's ttk entry-3.1: the text starts 3 pixels in, the border and
    // the padding, in each theme of Tk.
    for ([_][]const u8{ "default", "clam", "alt", "classic" }) |name| {
        const set = try std.fmt.allocPrint(t.allocator, "set th {s}", .{name});
        defer t.allocator.free(set);
        _ = try h.eval(set);
        const script = "destroy .e; ttk::style theme use $th; pack [ttk::entry .e -font TkFixedFont -width 20]; update; " ++
            "list [ztk::style theme] [lrange [.e bbox 0] 0 1] [expr {[winfo reqwidth .e] - 20 * [font measure TkFixedFont 0]}]";
        const want = try std.fmt.allocPrint(t.allocator, "{s} {{3 3}} 6", .{name});
        defer t.allocator.free(want);
        try t.expectEqualStrings(want, try h.eval(script));
    }
    _ = try h.eval("ztk::style theme modern");
    try t.expectEqualStrings("modern", try h.eval("ttk::style theme use"));
}

test "ttk: the image elements of a layout draw again as the node cache of Tk 9.1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    defer _ = h.eval("::ztk::priv::testimages off") catch {};
    try expectAll(&h, &.{
        .{ "::ztk::priv::testimages on; image create test nc.base -variable log; image create test nc.alt -variable log; set log {}", "" },
        .{ "ttk::style element create Nc.map image {nc.base alternate nc.alt} -sticky nswe; ttk::style layout Nc.TFrame {Nc.map -sticky nswe}", "" },
        .{ "pack [ttk::frame .f -style Nc.TFrame -width 60 -height 40]; update; list [winfo width .f] [winfo height .f] $log", "60 40 {{nc.base display 0 0 30 15}}" },
        // A draw with nothing changed logs nothing.
        .{ "set log {}; event generate .f <Expose>; update idletasks; set log", "" },
        // The state picks the image of the map.
        .{ ".f state alternate; update idletasks; set log", "{nc.alt display 0 0 30 15}" },
        // A change of the content draws again only at an Expose.
        .{ "set log {}; nc.alt changed 0 0 30 15 30 15; update; set log", "" },
        .{ "event generate .f <Expose>; update idletasks; set log", "{nc.alt display 0 0 30 15}" },
        // A new size draws again.
        .{ "set log {}; .f configure -width 90; update; set log", "{nc.alt display 0 0 30 15}" },
    });
}

// The rows and sizes come from wish 9.1 and 8.6 with the same script.
test "ttk: the -border, -padding, and -sticky of an image element" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\image create photo src -width 9 -height 9
        \\src put #ff0000 -to 0 0 9 9; src put #00ff00 -to 3 0 6 9; src put #0000ff -to 0 3 9 6; src put #ffffff -to 3 3 6 6
        \\image create photo kid -width 2 -height 2; kid put #000000 -to 0 0 2 2
        \\ttk::style element create Kid.k image kid
        \\ttk::style element create Nine.bg image src -border 3 -sticky nswe
        \\ttk::style layout Nine.TFrame {Nine.bg -sticky nswe}
        \\ttk::style element create Pad.bg image src -border {3 0} -sticky e
        \\ttk::style layout Pad.TLabel {Pad.bg -sticky {} -children {Kid.k -sticky {}}}
        \\proc rows {w} {
        \\    set p [image create photo -data [ztk::snapshot $w]]
        \\    set out {}
        \\    for {set y 0} {$y < [image height $p]} {incr y} {
        \\        set r ""
        \\        for {set x 0} {$x < [image width $p]} {incr x} {
        \\            lassign [$p get $x $y] R G B
        \\            append r [expr {$R>200&&$G>200&&$B>200 ? "W" : $R>200 ? "r" : $G>200 ? "g" : $B>200 ? "b" : $R<40&&$G<40&&$B<40 ? "k" : "."}]
        \\        }
        \\        lappend out $r
        \\    }
        \\    return $out
        \\}
        \\wm geometry . 200x100
        \\place [ttk::frame .a -style Nine.TFrame -width 20 -height 14] -x 0 -y 0
        \\place [ttk::frame .b -style Nine.TFrame] -x 30 -y 0
        \\place [ttk::label .c -style Pad.TLabel] -x 60 -y 0 -width 4 -height 9
        \\update
    );
    try expectAll(&h, &.{
        // The corners stay, the edges and the center fill with copies.
        .{ "rows .a", "rrrggggggggggggggrrr rrrggggggggggggggrrr rrrggggggggggggggrrr bbbWWWWWWWWWWWWWWbbb bbbWWWWWWWWWWWWWWbbb bbbWWWWWWWWWWWWWWbbb bbbWWWWWWWWWWWWWWbbb bbbWWWWWWWWWWWWWWbbb bbbWWWWWWWWWWWWWWbbb bbbWWWWWWWWWWWWWWbbb bbbWWWWWWWWWWWWWWbbb rrrggggggggggggggrrr rrrggggggggggggggrrr rrrggggggggggggggrrr" },
        // A ttk::frame takes no size from its layout.
        .{ "list [winfo reqwidth .b] [winfo reqheight .b] [winfo reqwidth .c] [winfo reqheight .c]", "1 1 9 9" },
        // A box less its padding keeps 1 pixel, so the child shows.
        .{ "rows .c", "rrrr rrrr rrrr bbbk bbbk bbbb rrrr rrrr rrrr" },
    });
}

test "ttk: a theme create whose -settings fail keeps its name (ztk#885)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("image create photo p -width 4 -height 4");
    try std.testing.expectEqualStrings("1", try h.eval("catch {ttk::style theme create t885 -settings {ttk::style element create b2 image p; ttk::style element create b2 image p}}"));
    try std.testing.expectEqualStrings("1", try h.eval("expr {\"t885\" in [ttk::style theme names]}"));
    try std.testing.expectEqualStrings("1", try h.eval("catch {ttk::style theme create t885b -settings {error boom}}"));
    try std.testing.expectEqualStrings("1", try h.eval("expr {\"t885b\" in [ttk::style theme names]}"));
    _ = try h.eval("ttk::style theme use t885; ttk::style theme use default");
}

test "ttk: an image element create with a bad option registers nothing (ztk#885)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("image create photo p -width 4 -height 4");
    try std.testing.expectEqualStrings("1", try h.eval("catch {ttk::style element create x885 image p -border \"\\{\"}"));
    try std.testing.expectEqualStrings("0", try h.eval("expr {\"x885\" in [ttk::style element names]}"));
    try std.testing.expectEqualStrings("0", try h.eval("catch {ttk::style element create x885 image p}"));
}

test "ttk::style: a size past the pixel range is cut to the range" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        // The check of the font reports such a size as a background error.
        .{ "interp bgerror {} list; ttk::style configure Big.TButton -font {Helvetica 2000000000}; ttk::button .a -text x -style Big.TButton; pack .a; update; expr {[winfo reqheight .a] > 100}", "1" },
        .{ "ttk::style configure Big.TButton -font {Helvetica -2147483648}; update; expr {[winfo reqheight .a] > 100}", "1" },
        .{ "destroy .a; ttk::style layout L2.TButton {Button.border -children {Button.padding}}; ttk::style configure L2.TButton -borderwidth 2000000000 -padding 2000000000; " ++
            "ttk::button .b -text x -style L2.TButton; pack .b; update; winfo reqwidth .b", "16777216" },
        .{ "destroy .b; image create photo im -width 4 -height 4; ttk::style element create el.p image im -padding {2000000000 0 0 0}; " ++
            "ttk::style layout L1.TButton {el.p -children {el.p -children {el.p -sticky nswe}}}; ttk::button .b -text x -style L1.TButton; pack .b; update; winfo reqwidth .b", "16777216" },
        .{ "destroy .b; ttk::style element create el.w image im -width 2000000000 -height 2000000000 -border 2147483647; " ++
            "ttk::style layout L3.TButton {el.w -side left el.w -side left el.w -side left}; ttk::button .b -text x -style L3.TButton; pack .b; update; winfo reqwidth .b", "16777216" },
    });
}

test "ttk::style layout: many elements, and many levels of -children" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "ttk::style layout Wide.TButton [string repeat {null } 60000]; ttk::button .b -style Wide.TButton; pack .b; update; winfo reqwidth .b", "1" },
        .{ "proc nest n {return \"[string repeat \"null -children \\{\" $n]null[string repeat \\} $n]\"}; ttk::style layout Deep.TButton [nest 100]; .b configure -style Deep.TButton; update; winfo reqwidth .b", "1" },
    });
    try expectErrors(&h, &.{.{ "ttk::style layout Deep.TButton [nest 101]", "Invalid -children value: more than 100 levels" }});
}
