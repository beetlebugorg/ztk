//! Tests of the dialogs that ztk draws (`src/library/dialogs.tcl`): each
//! dialog with keys and the pointer through `event generate`, the
//! results, a cancel, and the messages of `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const build_options = @import("build_options");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn expectEvals(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = h.eval(c[0]) catch |e| {
            std.debug.print("{s}: {}\n", .{ c[0], e });
            return e;
        };
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("in: {s}\n", .{c[0]});
            return e;
        };
    }
}

fn expectErrors(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = try h.evalError(c[0]);
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("in: {s}\n", .{c[0]});
            return e;
        };
    }
}

test "dialogs: tk_messageBox, tk_dialog, and the messages of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The messages of wish on X11, on each host.
    _ = try h.eval("set ::ztk::priv::windowingsystem x11");
    try expectEvals(&h, &.{
        .{ "after 10 {event generate [focus] <Key-Return>}; tk_messageBox -message hi -type yesno -icon question -title T -detail D", "yes" },
        .{ "winfo exists .__tk__messagebox", "0" },
        .{ "after 10 {event generate [focus] <Key-Escape>}; tk_messageBox -message hi -type yesnocancel", "cancel" },
        .{ "after 10 {event generate [focus] <Key-Escape>}; tk_messageBox -message hi -type yesno", "no" },
        .{ "after 10 {event generate [focus] <Key-Escape>}; tk_messageBox -message hi", "ok" },
        .{ "after 10 {event generate [focus] <Key-Return>}; tk_messageBox -message hi -type okcancel -default cancel", "cancel" },
        .{ "after 10 {set f [focus]; .__tk__messagebox.retry invoke}; tk_messageBox -type abortretryignore", "retry" },
        .{ "set f", ".__tk__messagebox.abort" },
        .{ "after 10 {set c [winfo class .__tk__messagebox]; set t [wm title .__tk__messagebox]; wm protocol .__tk__messagebox WM_DELETE_WINDOW}; after 20 {.__tk__messagebox.__cancel invoke}; tk_messageBox -type retrycancel -title Hello", "cancel" },
        .{ "list $c $t", "Dialog Hello" },
        .{ "after 10 {.d.button2 invoke}; tk_dialog .d Title Text questhead 1 A B C", "2" },
        .{ "after 10 {event generate [focus] <Key-Return>}; tk_dialog .d Title Text {} 1 A B C", "1" },
        .{ "after 10 {.d.__cancel invoke}; tk_dialog .d Title Text {} 0 A", "-1" },
    });
    try expectErrors(&h, &.{
        .{ "tk_messageBox -foo 1", "bad option \"-foo\": must be -default, -detail, -icon, -message, -parent, -title, or -type" },
        .{ "tk_messageBox -type foo", "bad -type value \"foo\": must be abortretryignore, ok, okcancel, retrycancel, yesno, or yesnocancel" },
        .{ "tk_messageBox -icon foo", "bad -icon value \"foo\": must be error, info, question, or warning" },
        .{ "tk_messageBox -type ok -default cancel", "bad -default value \"cancel\": must be abort, retry, ignore, ok, cancel, no, or yes" },
        .{ "tk_messageBox -parent .nope", "bad window path name \".nope\"" },
        .{ "tk_messageBox -message", "value for \"-message\" missing" },
        .{ "tk_dialog", "wrong # args: should be \"tk_dialog w title text bitmap default ?arg ...?\"" },
        .{ "tk_chooseColor -foo 1", "bad option \"-foo\": must be -initialcolor, -parent, or -title" },
        .{ "tk_chooseColor -initialcolor zzz", "unknown color name \"zzz\"" },
        .{ "::ztk::dialog::FileDialog dir -foo 1", "bad option \"-foo\": must be -initialdir, -mustexist, -parent, or -title" },
        .{ "::ztk::dialog::FileDialog open -foo 1", "bad option \"-foo\": must be -defaultextension, -filetypes, -initialdir, -initialfile, -multiple, -parent, -title, or -typevariable" },
        .{ "::ztk::dialog::FileDialog save -foo 1", "bad option \"-foo\": must be -confirmoverwrite, -defaultextension, -filetypes, -initialdir, -initialfile, -parent, -title, or -typevariable" },
        .{ "::ztk::dialog::FileDialog open -filetypes {{a}}", "bad file type \"a\", should be \"typeName {extension ?extensions ...?} ?{macType ?macTypes ...?}?\"" },
        .{ "ztk::toast hi -duration x", "expected integer but got \"x\"" },
        .{ "ztk::toast hi -foo 1", "bad option \"-foo\": must be -duration" },
        .{ "ztk::toast hi -duration", "value for \"-duration\" missing" },
        .{ "ztk::toast", "wrong # args: should be \"ztk::toast text ?arg ...?\"" },
    });
}

test "dialogs: the texts of a dialog come from the messages of msgcat in ::tk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // msgcat comes with the capability clock.
    try h.it.allow(@backingInt(ztcl.interp.Capability.clock));
    try expectEvals(&h, &.{
        .{ "namespace eval ::tk {::msgcat::mcset de Cancel Abbrechen; ::msgcat::mcset de Open \\u00d6ffnen}; ::msgcat::mclocale de; list", "" },
        .{ "after 10 {set b [list [.__tk__messagebox.ok cget -text] [.__tk__messagebox.cancel cget -text]]; event generate [focus] <Key-Escape>}; tk_messageBox -message hi -type okcancel", "cancel" },
        .{ "set b", "OK Abbrechen" },
        .{ "::ztk::dialog::Mc Open", "\u{d6}ffnen" },
        .{ "::msgcat::mclocale en; ::ztk::dialog::Mc Cancel", "Cancel" },
    });
}

test "dialogs: a dialog in the window of its parent, with its keys and the focus" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "set ::ztk::priv::dialogs_in_window 1; button .b; pack .b; update; focus .b; update; set m .__tk__messagebox; list", "" },
        // A frame of the class Dialog over a scrim in ".", with the grab and the focus on the default button.
        .{ "after 10 {set c [list [winfo class $m] [winfo toplevel $m] [winfo manager $m] [winfo manager ${m}__scrim] [grab current] [focus] [$m.__title cget -text]]; event generate [focus] <Key-Tab>; set f2 [focus]; event generate [focus] <Key-Return>}; tk_messageBox -type yesnocancel -default no -title Hello -message hi", "cancel" },
        .{ "list $c $f2", "{Dialog . place place .__tk__messagebox .__tk__messagebox.no Hello} .__tk__messagebox.cancel" },
        // After the answer, the dialog, its scrim, and the grab are gone, and the focus is back.
        .{ "list [winfo exists $m] [winfo exists ${m}__scrim] [grab current] [focus]", "0 0 {} .b" },
        .{ "after 10 {event generate [focus] <Key-Escape>}; tk_messageBox -type yesno -message hi", "no" },
        .{ "after 10 {event generate [focus] <Key-Return>}; tk_messageBox -type abortretryignore -default ignore -message hi", "ignore" },
        // Shift-Tab from the first button goes to the last button of the dialog.
        .{ "after 10 {event generate [focus] <Shift-Key-Tab>; event generate [focus] <Key-Return>}; tk_dialog .d Title Text {} 0 A B C", "2" },
        .{ "after 10 {event generate .__tk__color.top.sw.c10 <Button-1>; event generate [focus] <Key-Return>}; tk_chooseColor", "#3b82f6" },
    });
}

test "dialogs: a wait that ends with an error releases the grab and deletes the dialog" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // No timer and no display: the wait cannot end.
    try expectEvals(&h, &.{
        .{ "list [catch {tk_messageBox -message hi} e] $e", "1 {can't wait for variable \"::ztk::dialog::answer\": would wait forever}" },
        .{ "list [grab current] [winfo exists .__tk__messagebox]", "{} 0" },
    });
}

var steps: u32 = 0;

/// A wait step of a host (`App.wait_step`): the events that wait, and a press of Return at the third step.
fn hostStep(app: *@import("../app.zig").App) ztcl.Error!bool {
    steps += 1;
    _ = try app.doOneEvent(false);
    if (steps == 3) _ = try app.it.eval("event generate [focus] <Key-Return>");
    return true;
}

test "dialogs: a wait step of the host runs the wait of a dialog" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    steps = 0;
    h.app.wait_step = hostStep;
    try expectEvals(&h, &.{
        .{ "set ::ztk::priv::dialogs_in_window 1; tk_messageBox -type okcancel -message hi", "ok" },
    });
    try t.expectEqual(@as(u32, 3), steps);
}

test "dialogs: tk_chooseColor with a swatch, the hex entry, and a cancel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "after 10 {event generate [focus] <Key-Return>}; tk_chooseColor -initialcolor red", "#ff0000" },
        .{ "after 10 {event generate .__tk__color.top.sw.c10 <Button-1>; .__tk__color.bot.ok invoke}; tk_chooseColor", "#3b82f6" },
        .{ "after 10 {set ::ztk::dialog::color(hex) #102030; .__tk__color.bot.ok invoke}; tk_chooseColor", "#102030" },
        .{ "after 10 {event generate [focus] <Key-Escape>}; tk_chooseColor -initialcolor blue", "" },
        .{ "winfo exists .__tk__color", "0" },
    });
}

test "dialogs: tk_chooseColor gives a native color dialog its options" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A stand-in for the command of a backend with colorDialog.
    try expectEvals(&h, &.{
        .{ "proc ::ztk::priv::nativecolor {title r g b parent} {list $title $r $g $b $parent}; tk_chooseColor -initialcolor #102030 -title Pick", "Pick 16 32 48 ." },
        .{ "tk_chooseColor", "{Choose a color} 128 128 128 ." },
        .{ "rename ::ztk::priv::nativecolor {}; winfo exists .__tk__color", "0" },
    });
}

test "dialogs: ztk::inject dialog answers the next dialog" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        // The dialogs that ztk draws.
        .{ "ztk::inject . dialog yes; tk_messageBox -type yesno -message hi", "yes" },
        .{ "ztk::inject . dialog; tk_messageBox -type yesno -message hi", "no" },
        .{ "ztk::inject . dialog; tk_messageBox -type okcancel -message hi", "cancel" },
        .{ "ztk::inject . dialog #ff0000; tk_chooseColor", "#ff0000" },
        .{ "ztk::inject . dialog 1; tk_dialog .d T hi {} 0 A B", "1" },
        .{ "list [info exists ::ztk::priv::dialog_answer] [winfo exists .d] [winfo exists .__tk__messagebox]", "0 0 0" },
        // The fake file dialog of the backend.
        .{ "ztk::inject . dialog {/w/a b.txt}; tk_getOpenFile", "/w/a b.txt" },
        .{ "ztk::inject . dialog {/w/a b.txt} /w/c.txt; tk_getOpenFile -multiple 1", "{/w/a b.txt} /w/c.txt" },
        .{ "ztk::inject . dialog; tk_getSaveFile", "" },
        .{ "ztk::inject . dialog /w; tk_chooseDirectory", "/w" },
        // The file dialog that ztk draws.
        .{ "set ::ztk::dialog::fakefs {home /h items {/h/x.txt {f 1 0}}}; ztk::inject . dialog /h/x.txt /h/y.txt; ::ztk::dialog::FileDialog open -multiple 1", "/h/x.txt /h/y.txt" },
        .{ "ztk::inject . dialog; ::ztk::dialog::FileDialog save", "" },
        .{ "unset ::ztk::dialog::fakefs; info exists ::ztk::priv::dialog_answer", "0" },
    });
}

test "dialogs: tk fontchooser show draws a dialog with no font dialog of the backend" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "info procs ::tk::fontchooser::Configure", "::tk::fontchooser::Configure" },
        .{ "set ::log {}; bind . <<TkFontchooserVisibility>> {lappend ::log vis}; bind . <<TkFontchooserFontChanged>> {lappend ::log font}", "" },
        // The dialog does not wait: show returns, and the dialog shows.
        .{ "tk fontchooser configure -title Hello -font {Courier 14 bold} -command {lappend ::log got}; tk fontchooser show; update; list [winfo exists $::tk_dialog] [wm title $::tk_dialog] [winfo parent $::tk_dialog] [tk fontchooser configure -visible]", "1 Hello . 1" },
        .{ "list [$::tk_dialog.top.size.lb get [$::tk_dialog.top.size.lb curselection]] [$::tk_dialog.top.style.lb curselection] [winfo ismapped $::tk_dialog.apply]", "14 2 1" },
        // A click in the size list and on Italic shows in the sample.
        .{ "set d $::tk_dialog; $d.top.size.lb selection clear 0 end; $d.top.size.lb selection set [lsearch [$d.top.size.lb get 0 end] 20]; event generate $d.top.size.lb <<ListboxSelect>>; update; lrange [$d.sf.sample cget -font] 1 end", "20 bold" },
        .{ "$d.top.style.lb selection clear 0 end; $d.top.style.lb selection set 3; event generate $d.top.style.lb <<ListboxSelect>>; set ::ztk::dialog::font(under) 1; $d.fx.under invoke; $d.fx.under invoke; lrange [$d.sf.sample cget -font] 1 end", "20 bold italic underline" },
        // A size typed in its field.
        .{ "$d.top.size.e delete 0 end; $d.top.size.e insert 0 9; focus $d.top.size.e; event generate $d.top.size.e <KeyRelease>; lindex [$d.sf.sample cget -font] 1", "9" },
        // Apply calls -command and keeps the dialog; OK closes it.
        .{ "set ::log {}; $d.apply invoke; update; list [lrange [lindex $::log 1] 1 end] [winfo exists $d]", "{9 bold italic underline} 1" },
        .{ "set ::log {}; $d.ok invoke; update; list [lindex $::log 0] [lindex $::log 2] [lindex $::log 3] [winfo exists $d] [tk fontchooser configure -visible] [lrange [tk fontchooser configure -font] 1 end]", "got font vis 0 0 {9 bold italic underline}" },
        // Cancel changes no font, and hide closes the dialog.
        .{ "set ::log {}; tk fontchooser show; update; $::tk_dialog.cancel invoke; update; set ::log", "vis vis" },
        .{ "tk fontchooser configure -command {}; tk fontchooser show; update; set d $::tk_dialog; set m [winfo ismapped $d.apply]; tk fontchooser hide; update; list $m [winfo exists $d] [tk fontchooser configure -visible]", "0 0 0" },
    });
}

test "dialogs: tk fontchooser show gives a native font dialog its options and takes its font" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        // With no font dialog, the options are only stored.
        .{ "tk fontchooser show; tk fontchooser configure -visible", "1" },
        .{ "tk fontchooser hide; tk fontchooser configure -visible", "0" },
        // A stand-in for the command of a backend with fontDialog. It
        // keeps its words and the value of -visible during the dialog.
        .{ "proc ::ztk::priv::nativefont {args} {set ::words $args; set ::during [tk fontchooser configure -visible]; return {{Segoe UI} 14 bold overstrike}}; set ::log {}", "" },
        .{ "bind . <<TkFontchooserVisibility>> {lappend ::log vis}; bind . <<TkFontchooserFontChanged>> {lappend ::log font}", "" },
        .{ "tk fontchooser configure -title Pick -font {Helvetica 12 bold italic underline} -command {lappend ::log got}; tk fontchooser show", "" },
        .{ "lrange $::words 2 end", "12 1 1 1 0 ." },
        .{ "list [lindex $::words 0] $::during [tk fontchooser configure -visible]", "Pick 1 0" },
        .{ "update; set ::log", "vis vis got {{Segoe UI} 14 bold overstrike} font" },
        .{ "tk fontchooser configure -font", "{Segoe UI} 14 bold overstrike" },
        // A cancel changes no font and calls no command.
        .{ "proc ::ztk::priv::nativefont {args} {return {}}; set ::log {}; tk fontchooser show; update; list $::log [tk fontchooser configure -font]", "{vis vis} {{Segoe UI} 14 bold overstrike}" },
        // An empty -font gives the default font of the app.
        .{ "proc ::ztk::priv::nativefont {args} {set ::words $args; return {}}; tk fontchooser configure -font {}; tk fontchooser show; expr {[lindex $::words 1] eq [font actual TkDefaultFont -family]}", "1" },
        .{ "rename ::ztk::priv::nativefont {}", "" },
    });
}

test "dialogs: the file dialog shows the items of ::ztk::dialog::fakefs" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{ "set ::ztk::dialog::fakefs {home /u/ada items {/u {d 1} /u/ada {d 1} /u/ada/Docs {d 2} /u/ada/a.txt {f 10 3} /u/ada/b.md {f 20 4}}}; lsort [::ztk::dialog::Fs glob /u/ada {} *]", "Docs a.txt b.md" },
        .{ "list [::ztk::dialog::Fs isdir /u/ada/Docs] [::ztk::dialog::Fs isdir /u/ada/a.txt] [::ztk::dialog::Fs exists /u/ada/b.md] [::ztk::dialog::Fs size /u/ada/b.md] [::ztk::dialog::Fs mtime /u/ada/b.md]", "1 0 1 20 4" },
        .{ "after 10 {set t .__tk_filedialog.main.list.t; set ::l [lmap id [$t children {}] {$t item $id -text}]; set ::ztk::dialog::fd(name) a.txt; event generate .__tk_filedialog.name.e <Key-Return>}; list [::ztk::dialog::FileDialog open -filetypes {{Text .txt}}] $::l", "/u/ada/a.txt {Docs a.txt}" },
        .{ "unset ::ztk::dialog::fakefs", "" },
    });
}

test "dialogs: the file dialogs list a folder and give paths" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectErrors(&h, &.{.{ "::ztk::dialog::FileDialog open", "the file dialogs need the file capability" }});
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    // The file commands see the folder examples/ as "/" (on Windows as
    // the drive of the folder, such as "C:/").
    const root = try std.fmt.allocPrint(t.allocator, "{s}/examples", .{build_options.repo_root});
    defer t.allocator.free(root);
    try ztcl.fsroot.setRoot(&h.it, root);
    _ = try h.eval("set dir /");
    try expectEvals(&h, &.{
        .{ "after 10 {set t .__tk_filedialog.main.list.t; set l [lmap id [$t children {}] {$t item $id -text}]; .__tk_filedialog.bot.cancel invoke}; list [catch {::ztk::dialog::FileDialog open -initialdir $dir -filetypes {{Tcl .tcl} {Style .css}}} e] $e", "0 {}" },
        .{ "expr {[lsearch $l gallery.tcl] >= 0 && [lsearch $l gallery.css] < 0}", "1" },
        .{ "after 10 {set ::ztk::dialog::fd(name) gallery.tcl; event generate .__tk_filedialog.name.e <Key-Return>}; file tail [::ztk::dialog::FileDialog open -initialdir $dir -typevariable ty -filetypes {{Tcl .tcl} {All *}}]", "gallery.tcl" },
        .{ "set ty", "Tcl" },
        .{ "after 10 {set t .__tk_filedialog.main.list.t; foreach id [$t children {}] {if {[$t item $id -text] eq \"gallery.tcl\"} {$t selection set $id}}; event generate $t <<TreeviewSelect>>; .__tk_filedialog.bot.ok invoke}; file tail [::ztk::dialog::FileDialog open -initialdir $dir]", "gallery.tcl" },
        .{ "after 10 {set ::ztk::dialog::fd(name) new; .__tk_filedialog.bot.ok invoke}; file tail [::ztk::dialog::FileDialog save -initialdir $dir -defaultextension .tcl]", "new.tcl" },
        .{ "after 10 {after 20 {set q [winfo exists .__tk__messagebox]; event generate [focus] <Key-Escape>; after 10 {.__tk_filedialog.bot.cancel invoke}}; set ::ztk::dialog::fd(name) gallery.tcl; .__tk_filedialog.bot.ok invoke}; ::ztk::dialog::FileDialog save -initialdir $dir", "" },
        .{ "set q", "1" },
        // The top of the root: "/", or on Windows its drive, such as "C:/".
        .{ "after 10 {.__tk_choosedir.bot.ok invoke}; expr {[::ztk::dialog::FileDialog dir -initialdir $dir] eq [file normalize /]}", "1" },
    });
}

test "dialogs: a toast slides in and goes away, and the banner style" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "set w [ztk::toast Saved -duration 50]", ".__ztk_toast1" },
        .{ "winfo class $w", "Label" },
        .{ "after 700 {set done 1}; vwait done; winfo exists $w", "0" },
        .{ "frame .b; ztk::class .b add banner; ztk::class .b", "banner" },
        // A toast that the script destroys during its slide ends the slide.
        .{ "set w [ztk::toast Gone -duration 10]; after 20; update; destroy $w; after 400 {set d2 1}; vwait d2; winfo exists $w", "0" },
        .{ "set w [ztk::toast Twice -duration 2000]; ztk::class $w", "toast" },
        // With less motion, the toast is at its place at once.
        .{ "ztk::animate reduce 1; set w [ztk::toast Now -duration 10]; expr {[dict get [place info $w] -y] == -[winfo reqheight $w] - 24}", "1" },
        .{ "after 300 {set d3 1}; vwait d3; winfo exists $w", "0" },
        // With less motion, the toast draws in the first frame after it
        // shows (ztk#2060): the center of its label differs from the
        // background of the window.
        .{ "wm geometry . 280x120; update; set w [ztk::toast Drawn -duration 60000]; update; set img [image create photo -data [ztk::snapshot .]]; expr {[$img get [expr {[winfo x $w] + [winfo width $w] / 2}] [expr {[winfo y $w] + 2}]] ne [$img get 2 2]}", "1" },
    });
}

test "dialogs: tk fontchooser configure checks its options as Tk does" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Tk's fontchooser.test, series 1.
    try expectErrors(&h, &.{
        .{ "tk fontchooser configure -z", "bad option \"-z\": must be -parent, -title, -font, -command, or -visible" },
        .{ "tk fontchooser configure -parent . -font", "value for \"-font\" missing" },
        .{ "tk fontchooser configure -title . -parent", "value for \"-parent\" missing" },
        .{ "tk fontchooser configure -parent abc", "bad window path name \"abc\"" },
        .{ "tk fontchooser configure -visible 1", "cannot change read-only option \"-visible\": use the show or hide command" },
    });
    try expectEvals(&h, &.{
        .{ "tk fontchooser configure -tit Pick; tk fontchooser configure -t", "Pick" },
        .{ "dict keys [tk fontchooser configure]", "-parent -title -font -command -visible" },
    });
}

test "dialogs: with the windowing system aqua, the options of Tk on macOS and -command (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem aqua");
    try expectErrors(&h, &.{
        .{ "tk_messageBox -foo 1", "bad option \"-foo\": must be -default, -detail, -icon, -message, -parent, -title, -type, or -command" },
    });
    _ = try h.eval("ztk::inject . dialog yes");
    try std.testing.expectEqualStrings("yes yes", try h.eval("set r [tk_messageBox -type yesno -command {set ::got}]; list $r $::got"));
}

test "dialogs: with aqua, Tk 9 gives the options of the file dialogs in the order of their names (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("set ::ztk::priv::windowingsystem aqua");
    try t.expectEqualStrings("bad option \"-foo\": must be -command, -initialdir, -message, -mustexist, -parent, or -title", try h.evalError("tk_chooseDirectory -foo 1"));
    try t.expectEqualStrings("bad option \"-foo\": must be -command, -defaultextension, -filetypes, -initialdir, -initialfile, -message, -multiple, -parent, -title, or -typevariable", try h.evalError("::ztk::dialog::FileDialog open -foo 1"));
    try t.expectEqualStrings("bad option \"-foo\": must be -command, -confirmoverwrite, -defaultextension, -filetypes, -initialdir, -initialfile, -message, -parent, -title, or -typevariable", try h.evalError("::ztk::dialog::FileDialog save -foo 1"));
}

test "dialogs: a stub names each proc of the scripts, and loads them at the first call" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var names: std.ArrayListUnmanaged(u8) = .empty;
    defer names.deinit(t.allocator);
    for (@import("../dialogs.zig").procs) |n| {
        try names.appendSlice(t.allocator, " ::");
        try names.appendSlice(t.allocator, n);
    }
    const set = try std.fmt.allocPrint(t.allocator, "set indexed [list {s}]", .{names.items});
    defer t.allocator.free(set);
    _ = try h.eval(set);
    _ = try h.eval(
        \\proc AllProcs {ns} {
        \\    set r [info procs ${ns}::*]
        \\    foreach c [namespace children $ns] {lappend r {*}[AllProcs $c]}
        \\    return $r
        \\}
        \\set before [AllProcs ::]
    );
    try t.expectEqualStrings("1 1", try h.eval("list [llength [info commands tk_messageBox]] [llength [info procs tk_messageBox]]"));
    // The first call of any of them loads all.
    try t.expectEqualStrings("1", try h.eval("llength [list [::ztk::dialog::InWindow]]"));
    try t.expectEqualStrings("", try h.eval(
        \\set made {}
        \\foreach p [AllProcs ::] {if {$p ni $before} {lappend made $p}}
        \\set d {}
        \\foreach p $made {if {$p ni $indexed} {lappend d "missing $p"}}
        \\# A proc that this platform does not make is no command after the
        \\# load.
        \\foreach p $indexed {
        \\    if {$p ni $made && [info commands $p] ne ""} {lappend d "stub $p"}
        \\}
        \\join $d "\n"
    ));
    try t.expectEqualStrings("1", try h.eval("llength [info procs tk_messageBox]"));
    // A second load changes nothing.
    try t.expectEqualStrings("", try h.eval("::ztk::priv::loaddialogs"));
}

test "dialogs: each command is a proc that a script can rename and wrap (#2510)" {
    const press =
        \\proc press {} {
        \\    if {[winfo exists .__tk__messagebox]} {.__tk__messagebox.ok invoke} else {after 20 press}
        \\}
        \\proc box {cmd} {after 1 press; after 3000 {set ::ztk::dialog::answer timeout}; $cmd -message hi -type ok}
        \\set log {}
        \\
    ;
    for ([_][2][]const u8{
        .{ "box tk_messageBox", "ok" },
        // A rename before the first use, with a wrapper of the script.
        .{ "rename tk_messageBox orig; proc tk_messageBox args {lappend ::log wrap; orig {*}$args}; list [box tk_messageBox] [box tk_messageBox] $log", "ok ok {wrap wrap}" },
        // The same after the first use.
        .{ "box tk_messageBox; rename tk_messageBox orig; proc tk_messageBox args {lappend ::log wrap; orig {*}$args}; list [box tk_messageBox] [box orig] $log", "ok ok wrap" },
        // A rename away, and a new proc in its place that calls nothing.
        .{ "rename tk_messageBox orig; list [box orig] [info commands tk_messageBox]", "ok {}" },
        .{ "proc tk_messageBox args {return mine}; list [tk_messageBox] [catch {tk_chooseColor -foo 1}] [tk_messageBox]", "mine 1 mine" },
        // A wrapper stays when another dialog loads the scripts.
        .{ "rename tk_messageBox orig; proc tk_messageBox args {lappend ::log wrap; orig {*}$args}; catch {tk_chooseColor -foo 1}; list [box tk_messageBox] $log", "ok wrap" },
        .{ "set r {}; foreach c {tk_messageBox tk_chooseColor tk_getOpenFile tk_getSaveFile tk_chooseDirectory tk_dialog} {lappend r [info procs $c] [info args $c] [expr {[info body $c] ne {}}]}; set r", "tk_messageBox args 1 tk_chooseColor args 1 tk_getOpenFile args 1 tk_getSaveFile args 1 tk_chooseDirectory args 1 tk_dialog {w title text bitmap default args} 1" },
        // The names of Tk on X11: a rename, and a wrapper that calls the
        // other name of the same dialog.
        .{ "rename ::tk::MessageBox orig; proc ::tk::MessageBox args {lappend ::log in; ::orig {*}$args}; list [box ::tk::MessageBox] $log", "ok in" },
        .{ "proc tk_messageBox args {tailcall ::tk::MessageBox {*}$args}; box tk_messageBox", "ok" },
        .{ "proc tk_chooseColor args {tailcall ::tk::dialog::color:: {*}$args}; string range [list [catch {tk_chooseColor -foo 1} e] $e] 0 18", "1 {bad option \"-foo" },
        .{ "rename ::tk::dialog::file:: saved; string range [list [catch {saved open -foo 1} e] $e] 0 18", "1 {bad option \"-foo" },
        // A part of a dialog under another name is an error, with no loop.
        .{ "rename ::ztk::dialog::Wait w; list [catch {w} e] $e", "1 {the command \"w\" of the dialogs of ztk has another name}" },
        .{ "list [catch {tk_dialog .d} e] $e", "1 {wrong # args: should be \"tk_dialog w title text bitmap default ?arg ...?\"}" },
        .{
            "list [catch {tk_messageBox -foo} e] $e [info procs tk_messageBox]",
            "1 {bad option \"-foo\": must be -default, -detail, -icon, -message, -parent, -title, " ++
                // Tk on macOS has -command too (ztk#1851).
                (if (builtin.os.tag == .macos) "-type, or -command" else "or -type") ++ "} tk_messageBox",
        },
    }) |c| {
        var h: Harness = undefined;
        @import("../testing.zig").next_drawn_files = true;
        try h.init();
        defer h.deinit();
        _ = try h.eval(press);
        t.expectEqualStrings(c[1], h.eval(c[0]) catch |e| {
            std.debug.print("script {s} failed: {s}\n", .{ c[0], h.it.str(h.it.result) catch "?" });
            return e;
        }) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "dialogs: a proc of the script stays when another dialog loads the scripts (#2510)" {
    var h: Harness = undefined;
    @import("../testing.zig").next_drawn_files = true;
    try h.init();
    defer h.deinit();
    var names: std.ArrayListUnmanaged(u8) = .empty;
    defer names.deinit(t.allocator);
    try names.appendSlice(t.allocator, "set names {tk_messageBox tk_dialog tk_chooseColor tk_getOpenFile tk_getSaveFile tk_chooseDirectory tk::fontchooser::Show tk::MessageBox tk::dialog::color:: tk::dialog::file::");
    for (@import("../dialogs.zig").procs) |n| {
        try names.append(t.allocator, ' ');
        try names.appendSlice(t.allocator, n);
    }
    try names.append(t.allocator, '}');
    _ = try h.eval(names.items);
    // Each one is a proc that gives its own name. It runs in its
    // namespace, and the load leaves no other command.
    try t.expectEqualStrings("", try h.eval(
        \\foreach n $names {proc ::$n args "list mine $n \[namespace current]"}
        \\foreach n $names {set was($n) [::$n]}
        \\::ztk::priv::loaddialogs
        \\set bad {}
        \\foreach n $names {if {[catch {::$n} r] || $r ne $was($n)} {lappend bad $n $r}}
        \\foreach ns {:: ::tk ::tk::dialog::color ::tk::dialog::file ::ztk::dialog} {lappend bad {*}[info commands "${ns}::* kept"]}
        \\set bad
    ));
}

test "dialogs: a proc of the script stays after an error of another dialog (#2510)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("mine", try h.eval("proc tk_messageBox {args} {return mine}; catch {tk_chooseColor -title}; tk_messageBox"));
    try t.expectEqualStrings("::ztk::dialog::ColorBox", try h.eval("info procs ::ztk::dialog::ColorBox"));
}

test "dialogs: a limit that ends the load loses no command, and the next call loads again (#2510)" {
    var ended: usize = 0;
    // Each limit ends the load at another place.
    for ([_][]const u8{ "-compute 1", "-compute 5", "-compute 20", "-compute 60", "-compute 100", "-compute 150", "-compute 200", "-compute 250", "-compute 300", "-compute 400", "-memory 1000", "-memory 20000", "-memory 60000", "-memory 200000" }) |limit| {
        var h: Harness = undefined;
        @import("../testing.zig").next_drawn_files = true;
        try h.init();
        defer h.deinit();
        _ = try h.eval("proc ::ztk::dialog::Wait args {return mine}");
        var buf: [96]u8 = undefined;
        const call = try std.fmt.bufPrint(&buf, "catch {{ztk::limit {s} {{tk_chooseColor -foo 1}}}}", .{limit});
        // A second end in the same place loses nothing more.
        for (0..2) |_| _ = try h.eval(call);
        if (!h.app.dialogs_loaded) ended += 1;
        try t.expectEqualStrings("mine", try h.eval("::ztk::dialog::Wait"));
        try t.expectEqualStrings("1 {bad option \"-foo", try h.eval("string range [list [catch {tk_chooseColor -foo 1} e] $e] 0 18"));
        try t.expectEqualStrings("mine {} 1", try h.eval("list [::ztk::dialog::Wait] [info commands {::ztk::dialog::* kept}] [llength [info procs ::ztk::dialog::ColorBox]]"));
        try t.expect(h.app.dialogs_loaded);
    }
    try t.expect(ended >= 4);
}

test "dialogs: a command made after a load that failed takes the place of the old one (#2510)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The first limit that ends the load while the command waits.
    try t.expectEqualStrings("1", try h.eval(
        \\proc ::ztk::dialog::Wait args {return old}
        \\for {set n 1} {$n < 500 && [info commands {::ztk::dialog::Wait kept}] eq ""} {incr n} {
        \\    catch {ztk::limit -compute $n {::ztk::priv::loaddialogs}}
        \\}
        \\llength [info commands {::ztk::dialog::Wait kept}]
    ));
    try t.expect(!h.app.dialogs_loaded);
    _ = try h.eval("proc ::ztk::dialog::Wait args {return new}; ::ztk::priv::loaddialogs");
    try t.expectEqualStrings("new", try h.eval("::ztk::dialog::Wait"));
}

test "dialogs: the load of the dialogs keeps the compute limit of the caller (#2510)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The scripts call `variable` in ::ztk::dialog: a proc of the user
    // there runs under the limit.
    _ = try h.eval("namespace eval ::ztk::dialog {proc variable args {while 1 {}}}");
    try t.expectEqualStrings("1", try h.eval("catch {ztk::limit -compute 20000 {::ztk::priv::loaddialogs}}"));
}

test "dialogs: the file dialog calls the tk_messageBox of the script (#2510)" {
    var h: Harness = undefined;
    @import("../testing.zig").next_drawn_files = true;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    const root = try std.fmt.allocPrint(t.allocator, "{s}/examples", .{build_options.repo_root});
    defer t.allocator.free(root);
    try ztcl.fsroot.setRoot(&h.it, root);
    // As in the test filebox-7.2 of Tk 9.1, before and after the first use.
    for (0..2) |_| try t.expectEqualStrings("1 {}", try h.eval(
        \\set got {}; rename tk_messageBox saved; proc tk_messageBox args {set ::got $args}
        \\after 10 {set ::ztk::dialog::fd(name) RUBBISH; .__tk_filedialog.bot.ok invoke; .__tk_filedialog.bot.cancel invoke}
        \\set r [tk_getOpenFile -initialdir /]
        \\rename tk_messageBox {}; rename saved tk_messageBox
        \\list [string match *RUBBISH* $got] $r
    ));
}
