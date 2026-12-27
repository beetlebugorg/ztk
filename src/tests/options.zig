//! Tests of `configure`, `cget`, and the option parsers. Each expected
//! text is the output of `wish` 8.6.16 for the same command.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const ztcl = @import("ztcl");
const options = @import("../options.zig");
const t = std.testing;

fn setup(h: *Harness) !void {
    try h.init();
    _ = try h.eval("frame .f -width 100 -height 50");
}

test "options: cget and configure" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try t.expectEqualStrings("100", try h.eval(".f cget -width"));
    _ = try h.eval(".f configure -bg red");
    try t.expectEqualStrings("red", try h.eval(".f cget -background"));
    try t.expectEqualStrings("-background background Background #d9d9d9 red", try h.eval(".f configure -bg"));
    try t.expectEqualStrings("2", try h.eval("llength [lindex [.f configure] 0]"));
    try t.expectEqualStrings("5", try h.eval("llength [lindex [.f configure] 1]"));
    try t.expectEqualStrings("-bd -borderwidth", try h.eval("lindex [.f configure] 0"));
    try t.expectEqualStrings("#f5f5f7", try h.eval("frame .x; .x cget -bg"));
    try t.expectEqualStrings("-borderwidth borderWidth BorderWidth 0 0", try h.eval(".x configure -bd"));
}

test "options: prefixes" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try t.expectEqualStrings("#f5f5f7", try h.eval(".f cget -backg"));
    try t.expectEqualStrings("unknown option \"-b\"", try h.evalError(".f cget -b"));
    try t.expectEqualStrings("unknown option \"-b\"", try h.evalError(".f configure -b"));
    try t.expectEqualStrings("unknown option \"-nosuch\"", try h.evalError(".f configure -nosuch 1"));
    _ = try h.eval(".f config -padx 4");
    try t.expectEqualStrings("4", try h.eval(".f cget -padx"));
}

test "options: type errors" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try t.expectEqualStrings("bad screen distance \"x\"", try h.evalError(".f configure -width x"));
    try t.expectEqualStrings("bad screen distance \"1.5x\"", try h.evalError(".f configure -padx 1.5x"));
    try t.expectEqualStrings("unknown color name \"nocolor\"", try h.evalError(".f configure -bg nocolor"));
    try t.expectEqualStrings("bad relief \"x\": must be flat, groove, raised, ridge, solid, or sunken", try h.evalError(".f configure -relief x"));
    try t.expectEqualStrings("can't modify -class option after widget is created", try h.evalError(".f configure -class X"));
    try t.expectEqualStrings("wrong # args: should be \".f cget option\"", try h.evalError(".f cget"));
    try t.expectEqualStrings("wrong # args: should be \".f cget option\"", try h.evalError(".f cget -width -height"));
}

test "options: missing values" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try t.expectEqualStrings("-width width Width 0 100", try h.eval(".f configure -width"));
    try t.expectEqualStrings("value for \"-height\" missing", try h.evalError(".f configure -width 1 -height"));
    try t.expectEqualStrings("value for \"-width\" missing", try h.evalError("frame .q -width"));
    try t.expectEqualStrings("value for \"-bg\" missing", try h.evalError("frame .r -bg"));
}

test "options: a failed configure changes nothing" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.evalError(".f configure -width 10 -bg nocolor");
    try t.expectEqualStrings("100", try h.eval(".f cget -width"));
}

test "options: a failed constructor leaves no widget" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try t.expectEqualStrings("unknown option \"-nosuch\"", try h.evalError("frame .g -nosuch 1"));
    try t.expectEqualStrings("0", try h.eval("winfo exists .g"));
    try t.expectEqualStrings("0", try h.eval("llength [info commands .g]"));
}

test "options: -class at creation" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval("frame .h -class Fancy");
    try t.expectEqualStrings("Fancy", try h.eval("winfo class .h"));
    try t.expectEqualStrings("Frame", try h.eval("winfo class .f"));
}

test "options: screen distances normalize as wish does" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    _ = try h.eval(".f configure -width 2.5");
    try t.expectEqualStrings("3", try h.eval(".f cget -width"));
    _ = try h.eval(".f configure -width 0.5");
    try t.expectEqualStrings("1", try h.eval(".f cget -width"));
    _ = try h.eval(".f configure -bd 2.5");
    try t.expectEqualStrings("3", try h.eval(".f cget -borderwidth"));
    _ = try h.eval(".f configure -width 99999999999");
    try t.expectEqualStrings("16777216", try h.eval(".f cget -width"));
}

test "options: parsePixels units" {
    const s = 96.0 / 72.0;
    try t.expectEqual(@as(?i32, 96), options.parsePixels("1i", s));
    try t.expectEqual(@as(?i32, 96), options.parsePixels("72p", s));
    try t.expectEqual(@as(?i32, 96), options.parsePixels("2.54c", s));
    try t.expectEqual(@as(?i32, 96), options.parsePixels("25.4m", s));
    try t.expectEqual(@as(?i32, 3), options.parsePixels("2.5", s));
    try t.expectEqual(@as(?i32, null), options.parsePixels("x", s));
    try t.expectEqual(@as(?i32, null), options.parsePixels("", s));
    try t.expectEqual(@as(?i32, null), options.parsePixels("c", s));
    try t.expectEqual(@as(?i32, null), options.parsePixels("inf", s));
}

test "options: the names and classes of the database equal wish" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // Parts 1 to 3 of each item, from `wish` 8.6.16 for the options of the class.
    const expected =
        "{-bd -borderwidth} {-borderwidth borderWidth BorderWidth} {-class class Class} " ++
        "{-relief relief Relief} {-background background Background} {-bg -background} " ++
        "{-colormap colormap Colormap} {-container container Container} " ++
        "{-cursor cursor Cursor} {-height height Height} " ++
        "{-highlightbackground highlightBackground HighlightBackground} " ++
        "{-highlightcolor highlightColor HighlightColor} " ++
        "{-highlightthickness highlightThickness HighlightThickness} " ++
        "{-padx padX Pad} {-pady padY Pad} {-takefocus takeFocus TakeFocus} " ++
        "{-visual visual Visual} {-width width Width}";
    const got = try h.eval("set r {}; foreach i [.f configure] { lappend r [lrange $i 0 [expr {[llength $i] == 2 ? 1 : 2}]] }; set r");
    try t.expectEqualStrings(expected, got);
}

test "options: invalid hash colors" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    try t.expectEqualStrings("invalid color name \"#12\"", try h.evalError(".f configure -bg #12"));
    try t.expectEqualStrings("invalid color name \"#gggggg\"", try h.evalError(".f configure -bg #gggggg"));
}

test "options: the create-only options of frame, labelframe, and toplevel (#644)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The errors of Tk on X11: Windows has its own for -use.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    // The messages and the error codes of wish 8.6.
    const cases = [_][3][]const u8{
        .{ "frame .a; .a configure -class X", "can't modify -class option after widget is created", "TK FRAME CREATE_ONLY" },
        .{ "labelframe .b; .b configure -visual best", "can't modify -visual option after widget is created", "TK FRAME CREATE_ONLY" },
        .{ "toplevel .c; .c configure -use 0x1", "can't modify -use option after widget is created", "TK FRAME CREATE_ONLY" },
        .{ "frame .d -colormap nowin", "bad window path name \"nowin\"", "TK LOOKUP WINDOW nowin" },
        .{ "frame .e -visual weird", "unknown or ambiguous visual name \"weird\": class must be best, directcolor, grayscale, greyscale, pseudocolor, staticcolor, staticgray, staticgrey, truecolor, or default", "TK LOOKUP VISUAL weird" },
        .{ "frame .f -visual d", "unknown or ambiguous visual name \"d\": class must be best, directcolor, grayscale, greyscale, pseudocolor, staticcolor, staticgray, staticgrey, truecolor, or default", "TK LOOKUP VISUAL d" },
        .{ "frame .g -visual {pseudo 8}", "couldn't find an appropriate visual", "TK VISUAL INAPPROPRIATE" },
        .{ "frame .h -visual {best 24 x}", "expected integer but got \"24 x\"", "TCL VALUE INTEGER" },
        .{ "toplevel .i -use bogus", "expected integer but got \"bogus\"", "TCL VALUE NUMBER" },
        .{ "toplevel .j -use 0x10", "couldn't create child of window \"0x10\"", "TK EMBED NO_TARGET" },
        .{ "frame .jf; toplevel .j2 -use [winfo id .jf]", "window \".jf\" doesn't have -container option set", "TK EMBED CONTAINER" },
        .{ "toplevel .jc -container 1; toplevel .j3 -use [winfo id .jc] -container 1", "windows cannot have both the -use and the -container option set", "TK FRAME CONTAINMENT" },
    };
    for (cases) |c| {
        const script = try std.fmt.allocPrint(t.allocator, "list [catch {{{s}}} m o] $m [dict get $o -errorcode]", .{c[0]});
        defer t.allocator.free(script);
        const want = try std.fmt.allocPrint(t.allocator, "1 {{{s}}} {{{s}}}", .{ c[1], c[2] });
        defer t.allocator.free(want);
        try t.expectEqualStrings(want, try h.eval(script));
    }
    // The widget of a failed creation does not stay.
    try t.expectEqualStrings("0 0", try h.eval("list [winfo exists .d] [winfo exists .j]"));
    // Values that wish accepts.
    _ = try h.eval("frame .k -visual t; frame .l -visual {truecolor 24}; frame .m -visual de; frame .n -colormap new; frame .o -colormap .; labelframe .p -visual .; toplevel .q -use {}");
    try t.expectEqualStrings("", h.err.items);
}

test "options: the checks and the results of ztk#692 match wish" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    // Each row: a script, and the result, the message, and the code that
    // wish 8.6 gives (`rc message code`).
    const rows = [_][2][]const u8{
        .{ "checkbutton .c1 -image noimage", "1 {image \"noimage\" doesn't exist} {TK LOOKUP IMAGE noimage}" },
        .{ "radiobutton .r1 -selectimage noimage", "1 {image \"noimage\" doesn't exist} {TK LOOKUP IMAGE noimage}" },
        .{ "checkbutton .c2 -tristateimage noimage", "1 {image \"noimage\" doesn't exist} {TK LOOKUP IMAGE noimage}" },
        .{ "labelframe .l2 -labelwidget .nowin", "1 {bad window path name \".nowin\"} {TK LOOKUP WINDOW .nowin}" },
        .{ "labelframe .l3 -labelwidget .", "1 {can't use . as label in this frame} {TK GEOMETRY HIERARCHY}" },
        .{ "spinbox .s3 -buttoncursor nocursor", "1 {bad cursor spec \"nocursor\"} {TK VALUE CURSOR}" },
        .{ "panedwindow .p3 -sashcursor nocursor", "1 {bad cursor spec \"nocursor\"} {TK VALUE CURSOR}" },
        .{ "canvas .c4 -offset {x y z}", "1 {bad offset \"x y z\": expected \"x,y\", \"#x,y\", n, ne, e, se, s, sw, w, nw, or center} {TK VALUE OFFSET}" },
        .{ "canvas .c5 -offset #x,1", "1 {bad screen distance \"x\"} {TK VALUE FRACTIONAL_PIXELS}" },
        .{ "text .t4 -tabs {x}", "1 {bad screen distance \"x\"} {TK VALUE PIXELS}" },
        .{ "text .t5 -tabs {1c foo}", "1 {bad tab alignment \"foo\": must be left, right, center, or numeric} {TCL LOOKUP INDEX {tab alignment} foo}" },
        .{ "text .t6 -tabs {1c -1c}", "1 {tab stop \"-1c\" is not at a positive distance} {TK VALUE TAB_STOP}" },
        .{ "scale .s6 -to 2.5; .s6 cget -to", "0 3.0 {}" },
        .{ "scale .s7 -from -0.75 -to 10 -resolution 0.1 -tickinterval -3.5; list [.s7 cget -to] [.s7 cget -tickinterval] [.s7 get]", "0 {9.950000000000001 3.5 -0.0} {}" },
        .{ "scale .s8 -from 2.5 -to 10; .s8 set 4.5; .s8 get", "0 4 {}" },
        .{ "scale .s9 -from 0 -to 0.25 -resolution 0; .s9 set 0.123456; .s9 get", "0 0.123 {}" },
        .{ "frame .f7 -background {}; .f7 cget -background", "0 {} {}" },
        .{ "button .b7 -background {}", "1 {unknown color name \"\"} {TK LOOKUP COLOR {}}" },
        .{ "text .t13; .t13 tag remove foo 1.0 end; .t13 tag names", "0 {sel foo} {}" },
        .{ "panedwindow .p15; frame .x15; .p15 forget .x15 .nope", "0 {bad window path name \".nope\"} {}" },
        .{ "menu .m16; .m16 entryconfigure 0", "0 {{-background {} {} {} {}} {-state {} {} normal normal}} {}" },
        .{ "menu .m17; .m17 clone .m17c bad", "1 {bad menu type \"bad\": must be normal, tearoff, or menubar} {TCL LOOKUP INDEX {menu type} bad}" },
        .{ "menu .m18; .m18 clone", "1 {wrong # args: should be \".m18 clone newMenuName ?menuType?\"} {TCL WRONGARGS}" },
        .{ "entry .e1; .e1 index foo", "1 {bad entry index \"foo\"} {TK ENTRY BAD_INDEX}" },
        .{ "spinbox .e2; .e2 index sel.first", "1 {selection isn't in widget .e2} {TK SPINBOX NO_SELECTION}" },
        .{ "entry .e3; .e3 selection range a b", "1 {bad entry index \"b\"} {TK ENTRY BAD_INDEX}" },
        .{ "entry .e4; .e4 selection foo", "1 {bad selection option \"foo\": must be adjust, clear, from, present, range, or to} {TCL LOOKUP INDEX {selection option} foo}" },
        .{ "entry .e5; .e5 get x", "1 {wrong # args: should be \".e5 get\"} {TCL WRONGARGS}" },
        .{ "entry .e6 -width x", "1 {expected integer but got \"x\"} {TCL VALUE INTEGER}" },
    };
    for (rows) |r| {
        const script = try std.fmt.allocPrint(t.allocator, "set rc [catch {{{s}}} m o]; list $rc $m [expr {{$rc ? [dict get $o -errorcode] : {{}}}}]", .{r[0]});
        defer t.allocator.free(script);
        t.expectEqualStrings(r[1], try h.eval(script)) catch |e| {
            std.debug.print("row: {s}\n", .{r[0]});
            return e;
        };
    }
}

test "options: testobjconfig makes the option tables of config.test (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings(".foo", try h.eval("ztk::priv::testobjconfig alltypes .foo -boolean 0"));
    try t.expectEqualStrings("0", try h.eval(".foo cget -boolean"));
    try t.expectEqualStrings("expected boolean value but got \"maybe\"", try h.evalError(".foo configure -boolean maybe"));
    try t.expectEqualStrings("bad screen distance \"3x\"", try h.evalError(".foo configure -pixel 3x"));
}

test "options: testobjconfig of Tcl 9.1 takes an empty value of a null option (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    try t.expectEqualStrings("bad relief \"foo\": must be flat, groove, raised, ridge, solid, sunken, or \"\"", try h.evalError("::ztk::priv::testobjconfig alltypes .a -relief foo"));
    _ = try h.eval("::ztk::priv::testobjconfig alltypes .b -stringtable {} -anchor {}");
    try t.expectEqualStrings("expected integer but got \"x\"", try h.evalError(".b configure -integer x"));
    try t.expectEqualStrings("", try h.eval(".b cget -boolean"));
    _ = try h.eval("destroy .b; ::ztk::priv::testobjconfig chain1 .c1; ::ztk::priv::testobjconfig chain2 .c2; ::ztk::priv::testobjconfig chain3 .c3");
    try t.expectEqualStrings("3 4 -three 2 2 -one", try h.eval("::ztk::priv::testobjconfig info chain2"));
}

test "options: an empty -activeforeground, -selectforeground, or -disabledforeground is accepted as in wish 8.6 (ztk#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cases = [_][2][]const u8{
        .{ "button", "-activeforeground" },      .{ "checkbutton", "-activeforeground" },
        .{ "radiobutton", "-activeforeground" }, .{ "label", "-activeforeground" },
        .{ "listbox", "-disabledforeground" },   .{ "listbox", "-selectforeground" },
        .{ "text", "-selectforeground" },        .{ "canvas", "-selectforeground" },
    };
    var buf: [256]u8 = undefined;
    for (cases) |c| {
        const s = try std.fmt.bufPrint(&buf, "destroy .w; {s} .w {s} {{}}; pack .w; update; list [.w cget {s}] [lindex [.w configure {s}] 3]", .{ c[0], c[1], c[1], c[1] });
        const got = try h.eval(s);
        try t.expect(std.mem.startsWith(u8, got, "{} #"));
    }
    // A selection and a disabled state draw with the empty colors.
    _ = try h.eval("destroy .w; text .w -selectforeground {}; .w insert end hello; .w tag add sel 1.0 1.3; pack .w; " ++
        "listbox .l -selectforeground {} -disabledforeground {}; .l insert end a b; .l selection set 0; .l configure -state disabled; pack .l; update");
}

// The traces configure the widget again while the first configure runs,
// and the first configure then fails. The expected text is the output of
// `wish` 8.6.16 (ztk#2501).
test "options: a failed configure with the same text gives back the text after a nested configure" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("1 aaaaaaaaaaaaaaaa newnew", try h.eval(
        \\label .l -text aaaaaaaaaaaaaaaa
        \\trace add variable v write {.l configure -text bbbbbbbbbbb; error x ;#}
        \\set out [catch {.l configure -text aaaaaaaaaaaaaaaa -textvariable v}]
        \\lappend out [.l cget -text]
        \\.l configure -text newnew
        \\lappend out [.l cget -text]
    ));
    // The spinbox puts -to back itself, with `setOne`.
    try t.expectEqualStrings("1 5.25 10.0 {-from from From 0 5.25}", try h.eval(
        \\spinbox .s -from 5.25 -to 10
        \\set out [catch {.s configure -from 5.25 -to 3}]
        \\lappend out [.s cget -from] [.s cget -to] [.s configure -from]
    ));
}

test "options: the error of a write trace does not reach a scale" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("0 0 1 0 3 3", try h.eval(
        \\trace add variable v write {error x ;#}
        \\scale .s -to 10
        \\set out [catch {.s configure -variable v}]
        \\lappend out [catch {.s configure -to 9}] [info exists v]
        \\lappend out [catch {.s set 3}] [.s get] $v
    ));
    try t.expectEqualStrings("0 7.125 0 4.0 4.0", try h.eval(
        \\ttk::scale .t -to 10 -value 5.25
        \\set u 7.125
        \\trace add variable u write {error x ;#}
        \\set out [catch {.t configure -variable u -value 5.25}]
        \\lappend out [.t cget -value] [catch {.t set 4}] [.t get] $u
    ));
}

/// The kind of the value of `script`, from the tag of the `Value`, and
/// its text.
fn kindOf(h: *Harness, script: []const u8) ![]const u8 {
    const v = try h.it.eval(script);
    const kind = switch (v) {
        .int => "int",
        .double => "double",
        .list => "list",
        else => "text",
    };
    return std.fmt.allocPrint(h.it.alloc(), "{s} {s}", .{ kind, try h.it.str(v) });
}

/// One option: the command of the widget, the option, a script that gives
/// its value or "" for the default, and the kind and the text of `cget` in
/// Tcl 8.6 mode and in Tcl 9.1 mode.
const Kind = struct { []const u8, []const u8, []const u8, []const u8, []const u8 };

fn expectKinds(rows: []const Kind) !void {
    inline for (.{ .v8_6, .v9_1 }, 0..) |version, k| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try h.it.setTclVersion(version);
        for (rows) |r| {
            const want = if (k == 0) r[3] else r[4];
            var buf: [400]u8 = undefined;
            errdefer std.debug.print("{s} {s} {s} at {s}\n", .{ r[0], r[1], r[2], @tagName(version) });
            _ = try h.eval(try std.fmt.bufPrint(&buf, "destroy .w; {s} .w", .{r[0]}));
            if (r[2].len > 0) _ = try h.eval(try std.fmt.bufPrint(&buf, ".w configure {s} [{s}]", .{ r[1], r[2] }));
            try t.expectEqualStrings(want, try kindOf(&h, try std.fmt.bufPrint(&buf, ".w cget {s}", .{r[1]})));
            // The option alone and the full list give the same value.
            try t.expectEqualStrings(want, try kindOf(&h, try std.fmt.bufPrint(&buf, "lindex [.w configure {s}] 4", .{r[1]})));
            try t.expectEqualStrings(want, try kindOf(&h, try std.fmt.bufPrint(&buf, "lindex [lsearch -inline -index 0 [.w configure] {s}] 4", .{r[1]})));
        }
    }
}

// The kinds of the tests below are the types that
// `tcl::unsupported::representation` gives in `wish` 8.6.16 and 9.1.0.
test "options: a boolean and an integer are numbers in cget and configure (ztk#885)" {
    try expectKinds(&.{
        .{ "listbox", "-exportselection", "", "int 1", "int 1" },
        .{ "listbox", "-setgrid", "string cat yes", "int 1", "int 1" },
        .{ "text", "-undo", "string cat true", "int 1", "int 1" },
        .{ "menu", "-tearoff", "string cat off", "int 0", "int 0" },
        .{ "scale", "-showvalue", "string cat 0", "int 0", "int 0" },
        .{ "ttk::entry", "-exportselection", "", "int 1", "int 1" },
        .{ "label", "-borderwidth", "string cat 3", "int 3", "int 3" },
        .{ "ttk::frame", "-width", "string cat 30", "int 30", "int 30" },
        // The older option table of the canvas and the scrollbar gives text.
        .{ "canvas", "-width", "string cat 30", "text 30", "text 30" },
        .{ "canvas", "-confine", "", "text 1", "text 1" },
        .{ "scrollbar", "-jump", "", "text 0", "text 0" },
        // A menubutton has two options of text in Tk 8.6 alone.
        .{ "menubutton", "-width", "string cat 7", "text 7", "int 7" },
        .{ "menubutton", "-height", "string cat 7", "text 7", "int 7" },
        .{ "menubutton", "-underline", "string cat 2", "int 2", "int 2" },
        .{ "menubutton", "-indicatoron", "", "int 0", "int 0" },
    });
}

test "options: a fractional distance and a floating-point option are doubles (ztk#885)" {
    try expectKinds(&.{
        // The frame of Tk 8.6 keeps whole pixels.
        .{ "frame", "-borderwidth", "string cat 2.5", "int 3", "double 2.5" },
        .{ "button", "-borderwidth", "string cat 2.5", "double 2.5", "double 2.5" },
        .{ "label", "-padx", "string cat 3m", "text 3m", "text 3m" },
        .{ "scale", "-to", "string cat 4", "double 4.0", "double 4.0" },
        .{ "scale", "-to", "", "double 100.0", "double 100.0" },
        .{ "scale", "-width", "string cat 2.5", "int 3", "double 2.5" },
        .{ "ttk::scale", "-from", "string cat 3", "int 3", "int 3" },
        .{ "ttk::scale", "-from", "string cat 2.5", "double 2.5", "double 2.5" },
        .{ "ttk::scale", "-to", "", "double 1.0", "double 1.0" },
        .{ "ttk::progressbar", "-maximum", "", "int 100", "double 100.0" },
        .{ "canvas", "-closeenough", "string cat 2.5", "text 2.5", "text 2.5" },
    });
}

test "options: the default and the value in configure are those of Tk (ztk#885)" {
    inline for (.{ .v8_6, .v9_1 }, .{ "int", "text" }) |version, scale| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try h.it.setTclVersion(version);
        inline for (.{
            .{ "text", "-undo", "text" },
            .{ "text", "-maxundo", "text" },
            .{ "scale", "-showvalue", "int" },
            .{ "listbox", "-exportselection", "int" },
            .{ "scale", "-width", scale },
            .{ "panedwindow", "-sashwidth", scale },
            .{ "ttk::scale", "-length", scale },
        }) |r| {
            errdefer std.debug.print("{s} {s} at {s}\n", .{ r[0], r[1], @tagName(version) });
            const got = try kindOf(&h, "destroy .w; " ++ r[0] ++ " .w; lindex [.w configure " ++ r[1] ++ "] 3");
            try t.expectEqualStrings(r[2], got[0..std.mem.indexOfScalar(u8, got, ' ').?]);
        }
        if (version == .v9_1) inline for (.{ "-rowheight", "-headingheight" }) |o| {
            // `configure` gives the height in use, as `cget` does, not 0.
            const height = try kindOf(&h, "destroy .w; ttk::treeview .w; .w cget " ++ o);
            try t.expect(std.mem.startsWith(u8, height, "int ") and !std.mem.eql(u8, height, "int 0"));
            try t.expectEqualStrings(height, try kindOf(&h, "lindex [.w configure " ++ o ++ "] 4"));
        };
    }
}

test "options: an option that Tk keeps as an object gives back a double or a list (ztk#885)" {
    try expectKinds(&.{
        .{ "checkbutton", "-onvalue", "expr 1+2", "int 3", "int 3" },
        .{ "checkbutton", "-onvalue", "", "text 1", "text 1" },
        .{ "checkbutton", "-tristatevalue", "expr 1+2", "int 3", "int 3" },
        .{ "radiobutton", "-value", "expr 1+2", "int 3", "int 3" },
        .{ "ttk::checkbutton", "-offvalue", "expr 1+2", "int 3", "int 3" },
        .{ "ttk::combobox", "-height", "expr 1+2", "int 3", "int 3" },
        .{ "checkbutton", "-offvalue", "expr 1+1.5", "double 2.5", "double 2.5" },
        .{ "radiobutton", "-value", "list a b", "list a b", "list a b" },
        .{ "ttk::radiobutton", "-value", "expr 1+2", "int 3", "int 3" },
        .{ "ttk::checkbutton", "-onvalue", "string cat 3", "text 3", "text 3" },
        // `b["text"] = 0` of tkinter gives 0, and `b["text"] = "0"` gives
        // "0". ztcl gives an int for the literal of a script, where Tk has
        // a text (docs/differences.md).
        .{ "button", "-text", "string cat 7", "text 7", "text 7" },
        .{ "button", "-text", "set v 7", "int 7", "int 7" },
        .{ "checkbutton", "-onvalue", "string cat -1", "text -1", "text -1" },
        .{ "entry", "-show", "expr 1+1.5", "text 2.5", "double 2.5" },
        .{ "button", "-text", "expr 1+2", "int 3", "int 3" },
        .{ "button", "-command", "list a b", "list a b", "list a b" },
        .{ "labelframe", "-text", "expr 1+2", "int 3", "int 3" },
        .{ "scale", "-takefocus", "expr 0+0", "int 0", "int 0" },
        .{ "scale", "-label", "expr 1+2", "text 3", "int 3" },
        .{ "listbox", "-takefocus", "expr 0+0", "text 0", "int 0" },
        .{ "listbox", "-yscrollcommand", "list a b", "text a b", "list a b" },
        .{ "entry", "-show", "expr 1+2", "text 3", "int 3" },
        .{ "ttk::entry", "-show", "expr 1+2", "text 3", "int 3" },
        .{ "menu", "-title", "expr 1+2", "int 3", "int 3" },
        .{ "message", "-text", "expr 1+2", "text 3", "text 3" },
        .{ "canvas", "-takefocus", "expr 0+0", "text 0", "text 0" },
        .{ "canvas", "-xscrollcommand", "list a b", "text a b", "text a b" },
    });
}

test "options: a list that a widget keeps does not change with the variable of the script (ztk#885)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    try t.expectEqualStrings("{a {b c} d} {a {b c} d} {a {b c} d}", try h.eval(
        \\proc keep {} {
        \\    set l [list a [list b c] d]
        \\    label .l -text $l
        \\    set out [list [.l cget -text]]
        \\    lset l 0 X; lset l 1 0 Y; lappend l Z
        \\    lappend out [.l cget -text]
        \\    set m [.l cget -text]
        \\    lset m 1 1 Q; lset m 2 R; lappend m S
        \\    lappend out [.l cget -text]
        \\}
        \\keep
    ));
    // The value goes away with a new one, with a failed configure of the
    // same call, and with the widget.
    try t.expectEqualStrings("list a b", try kindOf(&h, ".l configure -text [list a b]; .l cget -text"));
    _ = try h.evalError(".l configure -text [list c d] -bg nocolor");
    try t.expectEqualStrings("list a b", try kindOf(&h, ".l cget -text"));
    try t.expectEqualStrings("text new", try kindOf(&h, ".l configure -text new; .l cget -text"));
    // The value of a -textvariable comes first.
    try t.expectEqualStrings("text shown", try kindOf(&h, "set v shown; .l configure -text [list a b] -textvariable v; .l cget -text"));
    const n = h.it.held.list.items.len;
    _ = try h.eval("label .m -text [list a b]; .m configure -text [list a b]; destroy .m");
    try t.expectEqual(n, h.it.held.list.items.len);
}

test "options: an option that Tk reads as a list is a list (ztk#885)" {
    try expectKinds(&.{
        .{ "ttk::button", "-padding", "string cat 3", "list 3", "list 3" },
        .{ "ttk::frame", "-padding", "expr 1+2", "list 3", "list 3" },
        .{ "ttk::label", "-padding", "string cat {1 2}", "list 1 2", "list 1 2" },
        .{ "ttk::label", "-padding", "", "text ", "text " },
        // The string form of the script stays.
        .{ "ttk::label", "-padding", "string cat {1  2}", "list 1  2", "list 1  2" },
        .{ "ttk::combobox", "-values", "string cat {a {b c}}", "list a {b c}", "list a {b c}" },
        .{ "ttk::combobox", "-values", "expr 1+2", "list 3", "int 3" },
        .{ "ttk::combobox", "-values", "", "text ", "text " },
        .{ "spinbox", "-values", "list a b", "text a b", "list a b" },
        .{ "text", "-tabs", "string cat {10 20}", "list 10 20", "list 10 20" },
        .{ "text", "-tabs", "string cat {10.2 left 1c}", "list 10.2 left 1c", "list 10.2 left 1c" },
        .{ "ttk::treeview", "-columns", "string cat {a b}", "list a b", "list a b" },
        .{ "ttk::treeview", "-columns", "", "text ", "list " },
        // The list has the text `#all`, where a plain list gives `{#all}`.
        .{ "ttk::treeview", "-displaycolumns", "", "list #all", "list #all" },
        .{ "ttk::treeview", "-displaycolumns", "list", "text ", "list " },
        .{ "ttk::treeview", "-show", "", "list tree headings", "list tree headings" },
        .{ "ttk::button", "-image", "image create photo im1", "list im1", "list im1" },
        .{ "button", "-image", "image create photo im1", "text im1", "text im1" },
    });
}

test "options: the classic widgets of win32 have the colors of the system of Windows" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; ztk::style theme classic");
    _ = try h.eval("button .b; entry .e");
    try t.expectEqualStrings("SystemButtonFace", try h.eval(".b cget -background"));
    try t.expectEqualStrings("SystemButtonText", try h.eval(".b cget -foreground"));
    try t.expectEqualStrings("SystemWindow", try h.eval(".e cget -background"));
    try t.expectEqualStrings("-highlightcolor highlightColor HighlightColor SystemWindowFrame SystemWindowFrame", try h.eval(".e configure -highlightcolor"));
    try t.expectEqualStrings("61680 61680 61680", try h.eval("winfo rgb . SystemButtonFace"));
}

// The values are those of wish 9.1.0 on Windows (tests/tk-fuzz-win.tsv).
test "options: the other defaults of the classic widgets of win32 (ztk#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; ztk::style theme classic");
    _ = try h.eval("button .b; canvas .c; scale .s; spinbox .p; text .t; menu .m; scrollbar .y");
    try t.expectEqualStrings("2", try h.eval(".b cget -borderwidth"));
    try t.expectEqualStrings("2", try h.eval(".c cget -highlightthickness"));
    try t.expectEqualStrings("2", try h.eval(".s cget -highlightthickness"));
    try t.expectEqualStrings("0", try h.eval(".p cget -highlightthickness"));
    try t.expectEqualStrings("0", try h.eval(".t cget -highlightthickness"));
    try t.expectEqualStrings("flat flat", try h.eval("list [.m cget -relief] [.m cget -activerelief]"));
    try t.expectEqualStrings("{Segoe UI} 9", try h.eval(".m cget -font"));
    try t.expectEqualStrings("0", try h.eval(".y cget -borderwidth"));
    // The size of a scale counts the highlight of 2.
    try t.expectEqualStrings("1", try h.eval("scale .s2 -highlightthickness 2; expr {[winfo reqheight .s] == [winfo reqheight .s2]}"));
}

test "options: a widget made before the classic look takes the defaults of win32 at the change (ztk#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; canvas .a -width 100 -height 10; ztk::style theme classic; canvas .b -width 100 -height 10");
    try t.expectEqualStrings("2", try h.eval(".a cget -highlightthickness"));
    try t.expectEqualStrings("1", try h.eval("expr {[winfo reqwidth .a] == [winfo reqwidth .b]}"));
}

test "options: the colors of the system of Windows are no colors with x11, as in Tk (ztk#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("unknown color name \"SystemButtonFace\"", try h.evalError("button .b -background SystemButtonFace"));
    _ = try h.eval("set ::ztk::priv::windowingsystem win32");
    try t.expectEqualStrings("61680 61680 61680", try h.eval("winfo rgb . SystemButtonFace"));
}

// The names of the system colors are valid by the windowing system of the
// first app of the thread. A child interpreter with Tk set the setting
// for itself before, and its end cleared it: with x11 the names became
// valid after a child ended, and with win32 they stopped while a child
// lived.
test "options: a child app with Tk keeps the system color names of the main app (ztk#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.interp));
    _ = try h.eval("set ::ztk::priv::windowingsystem win32");
    _ = try h.eval("interp create kid; load {} Tk kid");
    try t.expectEqualStrings("61680 61680 61680", try h.eval("winfo rgb . SystemButtonFace"));
    _ = try h.eval("interp delete kid");
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    _ = try h.eval("interp create kid2; load {} Tk kid2; interp delete kid2");
    try t.expectEqualStrings("unknown color name \"SystemButtonFace\"", try h.evalError("winfo rgb . SystemButtonFace"));
}

test "options: a clear background gives the color behind it (#2556)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The theme `modern` of the tests has a clear scrollbar, and the default
    // theme of the program has a clear label and message too.
    _ = try h.eval("frame .f -background #123456; scrollbar .f.s; scrollbar .s; pack .f .f.s .s; update");
    try std.testing.expectEqualStrings("#123456", try h.eval(".f.s cget -background"));
    try std.testing.expectEqualStrings("1", try h.eval("expr {[.s cget -background] eq [. cget -background]}"));
    // The frame behind it changes, and so does the answer.
    try std.testing.expectEqualStrings("#654321", try h.eval(".f configure -background #654321; .f.s cget -background"));
}

test "options: tk appname is the title of the main window until wm title (#2559)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try std.testing.expectEqualStrings("Shop", try h.eval("tk appname Shop; wm title ."));
    try std.testing.expectEqualStrings("Mine", try h.eval("wm title . Mine; tk appname Other; wm title ."));
    try std.testing.expectEqualStrings("", try h.eval("wm title . {}; tk appname Third; wm title ."));
}

// Each expected type below is that of `wish` 9.1.0, and of 8.6.16 where a
// row has two (ztk#2515).

/// Runs `setup`, then checks the type and the text of each script.
fn expectAll(version: anytype, setup_script: []const u8, rows: []const [2][]const u8) !void {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(version);
    _ = try h.eval(setup_script);
    for (rows) |r| {
        errdefer std.debug.print("{s} at {s}\n", .{ r[0], @tagName(version) });
        try t.expectEqualStrings(r[1], try kindOf(&h, r[0]));
    }
}

test "options: the sizes of ttk are numbers with the text of the script (ztk#2515)" {
    try expectKinds(&.{
        .{ "ttk::button", "-width", "string cat 402", "int 402", "int 402" },
        .{ "ttk::label", "-width", "string cat 10c", "text 10c", "text 10c" },
        .{ "ttk::label", "-width", "string cat 1.5", "double 1.5", "text 1.5" },
        .{ "ttk::label", "-width", "", "text ", "text " },
        .{ "ttk::frame", "-width", "string cat 403.4", "double 403.4", "double 403.4" },
        .{ "ttk::label", "-wraplength", "string cat 403.4", "double 403.4", "double 403.4" },
        .{ "ttk::scale", "-length", "string cat 10c", "text 10c", "text 10c" },
        .{ "ttk::notebook", "-width", "string cat 10c", "text 10c", "text 10c" },
        .{ "ttk::treeview", "-height", "string cat 12", "int 12", "int 12" },
        .{ "ttk::combobox", "-exportselection", "string cat false", "int 0", "int 0" },
        .{ "ttk::spinbox", "-wrap", "string cat yes", "text yes", "text yes" },
    });
}

test "options: the items of a list of distances are numbers (ztk#2515)" {
    inline for (.{ .v8_6, .v9_1 }) |v| try expectAll(v, "ttk::label .l -padding {1 2.5 3c}; text .t -tabs {10.2 left}; ttk::treeview .v -columns {a b} -displaycolumns {0 1}", &.{
        .{ "lindex [.l cget -padding] 0", "int 1" },
        .{ "lindex [.l cget -padding] 1", "double 2.5" },
        .{ "lindex [.l cget -padding] 2", "text 3c" },
        .{ "lindex [.t cget -tabs] 0", "double 10.2" },
        .{ "lindex [.t cget -tabs] 1", "text left" },
        .{ "lindex [.v cget -displaycolumns] 1", "int 1" },
    });
}

test "options: check, radio, and scale write a number for a number (ztk#2515)" {
    inline for (.{ .v8_6, .v9_1 }) |v| try expectAll(v,
        \\ttk::checkbutton .c -variable c -onvalue [expr {1+2}] -offvalue [string cat 4]
        \\ttk::radiobutton .r -variable r -value [expr {1+4}]
        \\checkbutton .k -variable k -onvalue [expr {1+2}]
        \\ttk::scale .s -from 0 -to 10 -variable s
        \\menu .m -tearoff 0
        \\.m add checkbutton -variable m -onvalue [expr {5+0}] -offvalue [expr {6+0}]
        \\.m add radiobutton -variable n -value [expr {7+0}]
    , &.{
        .{ ".c invoke; set c", "int 3" },
        .{ ".c invoke; set c", "text 4" },
        .{ ".r invoke; set r", "int 5" },
        .{ ".k select; set k", "int 3" },
        .{ ".s set 4; set s", "double 4.0" },
        .{ ".s get", "double 4.0" },
        .{ ".s configure -value [expr {2+2}]; .s get", "double 4.0" },
        .{ "ttk::scale .z -to 10 -value [expr {2+2}]; .z get", "int 4" },
        .{ ".m entrycget 0 -onvalue", "int 5" },
        .{ "set m", "int 6" },
        .{ ".m invoke 0; set m", "int 5" },
        .{ ".m invoke 1; set n", "int 7" },
        // A clone keeps the types too.
        .{ ".m clone .mc; .mc entrycget 0 -offvalue", "int 6" },
        .{ ".mc invoke 0; set m", "int 6" },
        .{ "set n 0; .mc invoke 1; set n", "int 7" },
    });
}

test "options: the values of the geometry managers and of wm have the types of Tk (ztk#2515)" {
    inline for (.{ .v8_6, .v9_1 }) |v| try expectAll(v,
        \\frame .g; frame .g.a; grid .g.a -padx {10 5} -pady 3
        \\frame .p; frame .p.a; pack .p.a -padx {10 5}
        \\frame .h; frame .h.a; place .h.a -x 5 -relx 0.5
        \\panedwindow .w; frame .w.a; .w add .w.a; .w paneconfigure .w.a -width 20 -padx 3
    , &.{
        .{ "dict get [grid info .g.a] -padx", "list 10 5" },
        .{ "lindex [dict get [grid info .g.a] -padx] 1", "int 5" },
        .{ "dict get [grid info .g.a] -pady", "int 3" },
        .{ "grid size .g", "list 1 1" },
        .{ "dict get [pack info .p.a] -padx", "list 10 5" },
        .{ "place info .h.a", "text -in .h -x 5 -relx 0.5 -y 0 -rely 0 -width {} -relwidth {} -height {} -relheight {} -anchor nw -bordermode inside" },
        .{ "lindex [place configure .h.a -x] 4", "int 5" },
        .{ ".w panecget .w.a -width", "int 20" },
        .{ ".w panecget .w.a -padx", "int 3" },
        .{ ".w panecget .w.a -hide", "int 0" },
        .{ ".w panecget .w.a -sticky", "text nesw" },
        .{ "wm resizable .", "list 1 1" },
        .{ "wm minsize .", "list 1 1" },
        .{ "wm attributes . -alpha", "double 1.0" },
        .{ "wm attributes . -topmost", "int 0" },
    });
}

test "options: the state of a ttk widget is one text (ztk#2515)" {
    inline for (.{ .v8_6, .v9_1 }) |v| try expectAll(v, "ttk::button .b", &.{
        .{ ".b state", "text " },
        .{ ".b state {focus disabled}", "text !disabled !focus" },
        .{ ".b state", "text disabled focus" },
        .{ ".b instate disabled", "int 1" },
    });
}

test "options: the values of a treeview keep their types (ztk#2515)" {
    inline for (.{ .v8_6, .v9_1 }, .{ "text 7", "int 7" }) |v, id| try expectAll(v,
        \\ttk::treeview .t -columns {a b}
        \\set i [.t insert {} end -text [expr {1+2}] -values [list [expr {1+2}] {x y}] -tags {p q}]
        \\.t heading a -text [expr {1+3}]
    , &.{
        .{ ".t item $i -text", "int 3" },
        .{ ".t item $i -values", "list 3 {x y}" },
        .{ "lindex [.t item $i -values] 0", "int 3" },
        .{ ".t set $i a", "int 3" },
        .{ ".t set $i b", "text x y" },
        .{ ".t set $i b [expr {4+5}]; .t set $i b", "int 9" },
        .{ ".t set $i a", "int 3" },
        .{ ".t item $i -tags", "list p q" },
        .{ ".t item $i -text {}; .t item $i -text", "text " },
        .{ ".t item $i -values {1  2}; .t item $i -values", "list 1  2" },
        .{ ".t heading a -text", "int 4" },
        .{ ".t insert {} end -id [expr {3+4}]", id },
        .{ ".t selection set 7; lindex [.t selection] 0", id },
    });
    // The bytes of an id come back as bytes in Tk 9.1.
    try expectAll(.v9_1, "ttk::treeview .t; .t insert {} end -id [binary format H* 62ff]; .t selection set [list [binary format H* 62ff]]", &.{
        .{ "regexp bytearray [::tcl::unsupported::representation [lindex [.t selection] 0]]", "int 1" },
        .{ "regexp bytearray [::tcl::unsupported::representation [lindex [.t children {}] 0]]", "int 1" },
    });
}

test "options: a photo gives text, and its data and format keep their types (ztk#2515)" {
    inline for (.{ .v8_6, .v9_1 }) |v| try expectAll(v,
        \\image create photo ph -width 5 -height 6
        \\image create bitmap bm
        \\ph configure -format {gif -index 0}
    , &.{
        .{ "ph cget -width", "text 5" },
        .{ "ph cget -gamma", "text 1.0" },
        .{ "ph configure -width", "text -width {} {} 0 5" },
        .{ "ph configure -format", "list -format {} {} {} {gif -index 0}" },
        .{ "ph cget -format", "text gif -index 0" },
        .{ "bm configure -data", "text -data {} {} {} {}" },
        .{ "image create photo p2 -data [binary format a* \"P6\\n1 1\\n255\\nabc\"]; regexp bytearray [::tcl::unsupported::representation [p2 cget -data]]", "int 1" },
    });
}

test "options: the kinds of the text widget (ztk#2515)" {
    try expectAll(.v9_1,
        \\text .t; frame .t.f; .t window create 1.0 -window .t.f -padx 7 -pady 1.5
        \\.t tag configure q -lmargin1 5 -spacing1 1.5 -tabs {10 20}
    , &.{
        .{ ".t window cget 1.0 -padx", "int 7" },
        .{ ".t window cget 1.0 -pady", "double 1.5" },
        .{ "lindex [.t window configure 1.0 -stretch] 4", "int 0" },
        .{ ".t tag cget q -lmargin1", "int 5" },
        .{ ".t tag cget q -spacing1", "double 1.5" },
        .{ ".t tag cget q -tabs", "list 10 20" },
    });
}

test "options: a kept number and a kept list are released (ztk#2515)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    const n = h.it.held.list.items.len;
    _ = try h.eval(
        \\ttk::checkbutton .c -onvalue [expr {1+2}] -offvalue [list a b]
        \\text .t
        \\.t peer create .p
    );
    // A configure that fails half way leaves the value.
    _ = try h.evalError(".c configure -onvalue [expr {4+5}] -offvalue [list c d] -image nosuch");
    try t.expectEqualStrings("int 3", try kindOf(&h, ".c cget -onvalue"));
    try t.expectEqualStrings("list a b", try kindOf(&h, ".c cget -offvalue"));
    _ = try h.eval(
        \\ttk::treeview .v -columns a
        \\.v insert {} end -id [expr {1+0}] -text [expr {1+1}] -values [list [expr {1+2}]]
        \\catch {.v insert {} end -id [expr {2+0}] -text [expr {1+1}] -open x}
        \\catch {.v insert {} end -id [expr {1+0}]}
        \\.v delete 1
        \\image create photo ph -format [list gif -index 0]
        \\catch {ph configure -format [list gif -index 1] -width x}
        \\image delete ph
        \\destroy .c .t .p .v
    );
    try t.expectEqual(n, h.it.held.list.items.len);
}
