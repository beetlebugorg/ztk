//! Tests of `ztk::document` with the headless backend. `ztk::inject .
//! dialog` answers the next dialog; a test that needs two answers wraps
//! `tk_messageBox` in a proc that logs the question and gives an answer.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn expectEvals(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = h.eval(c[0]) catch |e| {
            std.debug.print("script: {s}\nerror: {s}\n", .{ c[0], h.it.str(h.it.result) catch "?" });
            return e;
        };
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("script: {s}\n", .{c[0]});
            return e;
        };
    }
}

/// The tests show the title of X11 on each system: on macOS (aqua) the
/// mark of a change is `wm attributes -modified`, and the test "the mark
/// of a change on macOS" checks it.
const setup =
    \\set ::ztk::priv::windowingsystem x11
    \\set ::log {}
    \\proc rd {path} { lappend ::log [list read $path] }
    \\proc wr {path} { lappend ::log [list write $path] }
    \\proc nw {} { lappend ::log new }
    \\proc ch {} { lappend ::log [list changed [doc modified] [doc path]] }
    \\ztk::document create doc -app Vector -filetypes {{Vector .ztv}} -defaultextension .ztv -read rd -write wr -new nw -changed ch
;

test "document: open, modified, save, saveas, and the title" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{ setup, "doc" },
        .{ "list [wm title .] [doc path] [doc modified]", "{Untitled - Vector} {} 0" },
        .{ "doc modified 1; list [wm title .] $::log", "{*Untitled - Vector} {{changed 1 {}}}" },
        .{ "doc modified yes; llength $::log", "1" },
        // save of an untitled document asks for a path.
        .{ "set ::log {}; ztk::inject . dialog /w/a.ztv; doc save", "1" },
        .{ "list [wm title .] [doc path] [doc modified] $::log", "{a.ztv - Vector} /w/a.ztv 0 {{write /w/a.ztv} {changed 0 /w/a.ztv}}" },
        .{ "set ::log {}; doc save; set ::log", "{write /w/a.ztv}" },
        .{ "ztk::inject . dialog; doc saveas", "0" },
        .{ "set ::log {}; ztk::inject . dialog /w/b.ztv; list [doc saveas] $::log", "1 {{write /w/b.ztv} {changed 0 /w/b.ztv}}" },
        // open of a document with no change asks nothing.
        .{ "set ::log {}; list [doc open /w/c.ztv] [wm title .] $::log", "1 {c.ztv - Vector} {{read /w/c.ztv} {changed 0 /w/c.ztv}}" },
        .{ "set ::log {}; ztk::inject . dialog /w/d.ztv; list [doc open] $::log", "1 {{read /w/d.ztv} {changed 0 /w/d.ztv}}" },
        .{ "ztk::inject . dialog; doc open", "0" },
        .{ "doc path", "/w/d.ztv" },
        .{ "set ::log {}; list [doc new] [doc path] $::log", "1 {} {new {changed 0 {}}}" },
    });
}

test "document: the question before a change is lost" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{ setup, "doc" },
        .{
            \\rename tk_messageBox ::real_mb
            \\proc tk_messageBox {args} {
            \\    lappend ::log [list ask [dict get $args -message] [dict get $args -type]]
            \\    if {$::answer eq "yes"} { ztk::inject . dialog $::savepath }
            \\    return $::answer
            \\}
            \\set ::savepath {}
            \\doc open /w/a.ztv; doc modified 1; set ::log {}
            ,
            "",
        },
        .{ "set ::answer cancel; list [doc new] [doc modified] $::log", "0 1 {{ask {Save the changes to a.ztv?} yesnocancel}}" },
        .{ "set ::log {}; set ::answer cancel; list [doc close] [doc open /w/b.ztv] [doc path]", "0 0 /w/a.ztv" },
        // Yes saves to the path, and the open goes on.
        .{ "set ::log {}; set ::answer yes; list [doc open /w/b.ztv] $::log", "1 {{ask {Save the changes to a.ztv?} yesnocancel} {write /w/a.ztv} {changed 0 /w/a.ztv} {read /w/b.ztv} {changed 0 /w/b.ztv}}" },
        // No drops the changes.
        .{ "doc modified 1; set ::log {}; set ::answer no; list [doc new] [lrange $::log 1 end]", "1 {new {changed 0 {}}}" },
        // Yes on an untitled document asks for a path; a cancel there cancels.
        .{ "doc modified 1; set ::answer yes; list [doc close] [doc modified]", "0 1" },
        .{ "set ::savepath /w/n.ztv; set ::log {}; list [doc close] [doc path] [doc modified]", "1 /w/n.ztv 0" },
        // A close of a document with no change asks nothing.
        .{ "set ::log {}; list [doc close] $::log", "1 {}" },
    });
}

test "document: an error of -read or -write leaves the state" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{ setup, "doc" },
        .{ "doc open /w/a.ztv; doc modified 1; proc wr {path} { error {disk full} }; catch {doc save} m; list $m [doc modified] [doc path]", "{disk full} 1 /w/a.ztv" },
        .{ "proc rd {path} { error {bad file} }; doc modified 0; catch {doc open /w/b.ztv} m; list $m [doc path]", "{bad file} /w/a.ztv" },
    });
}

test "document: the close button, configure, and destroy" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{ "toplevel .t; ztk::document create d2 -window .t -app App", "d2" },
        .{ "list [wm title .t] [wm protocol .t WM_DELETE_WINDOW]", "{Untitled - App} {::ztk::priv::document_close d2}" },
        .{ "d2 cget -app", "App" },
        .{ "d2 configure -app", "App" },
        .{ "d2 configure -app Other; wm title .t", "Untitled - Other" },
        .{ "lrange [d2 configure] 0 3", "-window .t -app Other" },
        .{ "d2 modified 1; ztk::inject . dialog cancel; ::ztk::priv::document_close d2; winfo exists .t", "1" },
        .{ "ztk::inject . dialog no; ::ztk::priv::document_close d2; winfo exists .t", "0" },
        .{ "toplevel .u; d2 configure -window .u; wm protocol .u WM_DELETE_WINDOW", "::ztk::priv::document_close d2" },
        .{ "d2 destroy; list [info commands d2] [wm protocol .u WM_DELETE_WINDOW]", "{} {}" },
        .{ "ztk::document create d3 -window {}; rename d3 {}; info commands d3", "" },
    });
    try t.expectEqualStrings("unknown option \"-colour\"", try h.evalError("ztk::document create d4 -colour red"));
    try t.expectEqualStrings("", try h.eval("info commands d4"));
    try t.expectEqualStrings("bad window \"..x\": must be a toplevel", try h.evalError("ztk::document create d4 -window ..x"));
    try t.expectEqualStrings("bad window \".t2.f\": must be a toplevel", try h.evalError("toplevel .t2; frame .t2.f; ztk::document create d4 -window .t2.f"));
    try t.expectEqualStrings("{} t2", try h.eval("list [info commands d4] [wm title .t2]"));
    try t.expectEqualStrings("command \"set\" already exists", try h.evalError("ztk::document create set"));
    try t.expectEqualStrings("bad option \"make\": must be create", try h.evalError("ztk::document make x"));
    _ = try h.eval("ztk::document create d5");
    try t.expectEqualStrings("expected boolean value but got \"maybe\"", try h.evalError("d5 modified maybe"));
    try t.expectEqualStrings("bad option \"print\": must be change, close, cget, configure, destroy, export, modified, new, open, path, revert, save, or saveas", try h.evalError("d5 print"));
}

test "document: a destroy in a dialog of an action" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{ "ztk::document create d -window {}; d modified 1; rename tk_messageBox ::real_mb; proc tk_messageBox {args} { d destroy; return yes }; d close", "0" },
        .{ "info commands d", "" },
    });
}

const controller =
    \\set ::log {}
    \\set ::n 0
    \\proc rd {path} { lappend ::log [list read $path]; if {[string match *bad* $path]} { error "bad file" } }
    \\proc opener {path} {
    \\    set w [toplevel .w[incr ::n]]
    \\    ztk::document create doc$::n -window $w -app Vector -read rd
    \\}
    \\proc maker {type} { lappend ::log [list new $type]; opener {} }
    \\ztk::documents configure -types {{name Drawing ext {ztv ztx} role editor} {name SVG ext svg} {name PDF ext pdf role none}} -opencommand opener -newcommand maker
;

test "documents: open, find, list, typeof, and new" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{ controller, "" },
        .{ "ztk::documents cget -opencommand", "opener" },
        .{ "lindex [ztk::documents configure] 1", "-opencommand opener" },
        .{ "list [ztk::documents typeof /w/a.ZTV] [ztk::documents typeof /w/b.svg] [ztk::documents typeof /w/c.pdf]", "Drawing SVG {}" },
        .{ "ztk::documents open /w/a.ztv /w/b.svg", "doc1 doc2" },
        .{ "list [ztk::documents list] [doc1 path] [wm title .w2] $::log", "{doc1 doc2} /w/a.ztv {b.svg - Vector} {{read /w/a.ztv} {read /w/b.svg}}" },
        // A path that is open already gives its document.
        .{ "set ::log {}; list [ztk::documents open /w/b.svg] [ztk::documents find /w/b.svg] [ztk::documents find /w/x.svg] $::log", "doc2 doc2 {} {}" },
        .{ "catch {ztk::documents open /w/c.pdf} m; set m", "no document type for \"/w/c.pdf\"" },
        // An error of -read deletes the document and its window.
        .{ "catch {ztk::documents open /w/bad.ztv} m; list $m [ztk::documents list] [winfo exists .w3] [info commands doc3]", "{bad file} {doc1 doc2} 0 {}" },
        .{ "ztk::inject . dialog /w/d.ztx; ztk::documents open", "doc4" },
        .{ "ztk::inject . dialog; ztk::documents open", "" },
        .{ "set ::log {}; list [ztk::documents new] [ztk::documents new SVG] $::log", "doc5 doc6 {{new Drawing} {new SVG}}" },
        .{ "catch {ztk::documents new Text} m; set m", "no document type \"Text\"" },
        // The focus is in .w2, which the second open raised.
        .{ "ztk::documents current", "doc2" },
        // With the focus in no window of a document: the last document.
        .{ "doc6 destroy; focus -force .; update; ztk::documents current", "doc5" },
        .{ "focus -force .w1; update; ztk::documents current", "doc1" },
    });
}

test "documents: closeall, the options, and argv" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{ controller, "" },
        .{ "ztk::documents open /w/a.ztv /w/b.ztv; doc2 modified 1; ztk::inject . dialog cancel; ztk::documents closeall", "0" },
        .{ "doc2 modified 0; ztk::documents closeall", "1" },
        .{ "catch {ztk::documents configure -types {{name X role boss ext x}}} m; set m", "bad role \"boss\": must be editor, viewer, or none" },
        .{ "catch {ztk::documents configure -types {{name X}}} m; set m", "a document type needs ext" },
        .{ "catch {ztk::documents configure -size 1} m; set m", "unknown option \"-size\": must be -types, -opencommand, or -newcommand" },
        .{ "ztk::documents cget -newcommand", "maker" },
        // No -opencommand and no -newcommand.
        .{ "ztk::documents configure -opencommand {} -newcommand {}; catch {ztk::documents open /w/z.ztv} m; set m", "ztk::documents has no -opencommand" },
        .{ "set ::argv {/nowhere/a.ztv}; ztk::documents configure -opencommand opener; update; ztk::documents list", "doc1 doc2" },
    });
}

test "documents: the recent documents and their menu" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{ controller, "" },
        .{ "ztk::documents recent", "" },
        .{ "ztk::documents open /w/a.ztv /x/b.svg; ztk::documents recent", "/x/b.svg /w/a.ztv" },
        // A save puts its path first.
        .{ "ztk::inject . dialog /x/a.ztv; doc1 saveas; ztk::documents recent", "/x/a.ztv /x/b.svg /w/a.ztv" },
        .{ "menu .m -tearoff 0; ztk::documents recent menu .m; list [.m index end] [.m entrycget 0 -label] [.m entrycget 1 -label] [.m entrycget 2 -label] [.m type 3] [.m entrycget 4 -label] [.m entrycget 4 -state]", "4 /x/a.ztv b.svg /w/a.ztv separator {Clear Menu} normal" },
        .{ ".m entrycget 1 -command", "ztk::documents open /x/b.svg" },
        // A change fills the menu again.
        .{ "ztk::documents recent remove /x/a.ztv; list [ztk::documents recent] [.m entrycget 0 -label] [.m index end]", "{/x/b.svg /w/a.ztv} b.svg 3" },
        .{ "ztk::documents recent add /y/c.ztv; ztk::documents recent", "/y/c.ztv /x/b.svg /w/a.ztv" },
        // An open from the menu.
        .{ "doc2 destroy; destroy .w2; .m invoke 1; ztk::documents find /x/b.svg", "doc3" },
        .{ "ztk::documents recent clear; list [ztk::documents recent] [.m index end] [.m entrycget 0 -label] [.m entrycget 0 -state]", "{} 0 {Clear Menu} disabled" },
        .{ "destroy .m; ztk::documents recent add /z/d.ztv; ztk::documents recent", "/z/d.ztv" },
        .{ "catch {ztk::documents recent menu .w1} m; set m", "\".w1\" is not a menu" },
        // A menu with a tear-off entry keeps it.
        .{ "menu .t; ztk::documents recent menu .t; list [.t type 0] [.t entrycget 1 -label] [.t index end]", "tearoff d.ztv 3" },
        .{ "catch {ztk::documents recent sort} m; set m", "bad option \"sort\": must be add, clear, menu, or remove" },
    });
}

test "document: the change count and its save point" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "ztk::document create doc -window {}", "doc" },
        .{ "doc change done", "1" },
        .{ "doc change done", "1" },
        .{ "doc change cleared", "0" },
        // An undo past the save point, and a redo back to it.
        .{ "doc change undone", "1" },
        .{ "doc change redone", "0" },
        // An undo, then a new change: the save point cannot come back.
        .{ "doc change undone", "1" },
        .{ "doc change done", "1" },
        .{ "doc change undone", "1" },
        .{ "doc change redone", "1" },
        .{ "doc modified 0", "0" },
        .{ "doc modified 1", "1" },
        .{ "doc change done; doc change undone", "1" },
        .{ "doc modified 0; doc change done; doc change undone", "0" },
        .{ "catch {doc change maybe} m; set m", "bad change \"maybe\": must be done, undone, redone, or cleared" },
        .{ "catch {doc change} m; set m", "wrong # args: should be \"doc change done|undone|redone|cleared\"" },
    });
}

test "document: -history follows the undo stack of a text" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "set ::log {}; proc ch {} { lappend ::log [doc modified] }; text .t -undo 1; ztk::document create doc -history .t -changed ch", "doc" },
        .{ "doc modified", "0" },
        .{ ".t insert end abc; .t edit separator; update idletasks; doc modified", "1" },
        .{ "doc change cleared; doc modified", "0" },
        .{ ".t insert end def; .t edit separator; update idletasks; doc modified", "1" },
        // An undo back to the save point clears the mark, with no script.
        .{ ".t edit undo; update idletasks; doc modified", "0" },
        .{ ".t edit redo; update idletasks; doc modified", "1" },
        .{ ".t edit undo; .t insert end xyz; update idletasks; doc modified", "1" },
        .{ ".t edit undo; update idletasks; doc modified", "0" },
        // A reset of the stack keeps the text, and the state.
        .{ ".t edit reset; update idletasks; doc modified", "0" },
        .{ "set ::log", "1 0 1 0 1 0" },
        .{ "catch {doc configure -history .nope} m; set m", "bad window path name \".nope\"" },
        .{ "button .b; catch {doc configure -history .b} m; set m", "bad history \".b\": must be a text or a canvas" },
        .{ "doc cget -history", ".t" },
    });
}

test "document: -history follows the history of a canvas" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "canvas .c; .c history on; ztk::document create doc -history .c -window {}", "doc" },
        .{ ".c create rectangle 0 0 10 10; update idletasks; doc modified", "1" },
        .{ ".c history mark Add; doc modified 0", "0" },
        .{ ".c move all 5 5; .c history mark Move; update idletasks; doc modified", "1" },
        .{ ".c history undo; update idletasks; doc modified", "0" },
        .{ ".c history redo; update idletasks; doc modified", "1" },
        .{ ".c history undo; .c history undo; update idletasks; doc modified", "1" },
        .{ ".c history redo; update idletasks; doc modified", "0" },
        .{ ".c history clear; update idletasks; doc modified", "0" },
        // A save point in the open step: a mark keeps its position.
        .{ ".c move all 1 1; update idletasks; doc change cleared; doc modified", "0" },
        .{ ".c history mark Nudge; update idletasks; doc modified", "0" },
        .{ ".c history undo; update idletasks; doc modified", "1" },
    });
}

test "document: an atomic save keeps the old file on an error, and the mode" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try h.it.allow(@backingInt(ztcl.interp.Capability.channels));
    h.it.fs.host = true;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const n = try tmp.dir.realPath(t.io, &buf);
    const dir = buf[0..n];
    const a = t.allocator;
    const set_dir = try std.fmt.allocPrint(a, "set ::dir {{{s}}}", .{dir});
    defer a.free(set_dir);
    try expectEvals(&h, &.{
        .{ set_dir, dir },
        .{
            \\set ::f [file join $::dir note.txt]
            \\set ::text old
            \\proc wr {path} {
            \\    lappend ::paths $path
            \\    if {$::text eq "fail"} { error "disk full" }
            \\    set c [open $path w]; puts -nonewline $c $::text; close $c
            \\}
            \\proc rd {path} { set c [open $path]; set ::text [read $c]; close $c }
            \\ztk::document create doc -window {} -write wr -read rd
            \\set c [open $::f w]; puts -nonewline $c first; close $c
            \\set ::modes [dict exists [file attributes $::f] -permissions]
            \\if {$::modes} { file attributes $::f -permissions 0600 }
            \\doc open $::f
            \\set ::text
            ,
            "first",
        },
        // -write gets a new file in the same folder, renamed over the file.
        .{ "set ::text second; doc save", "1" },
        .{ "set c [open $::f]; set s [read $c]; close $c; set s", "second" },
        .{ "expr {[file normalize [file dirname [lindex $::paths end]]] eq [file normalize $::dir] && [lindex $::paths end] ne $::f}", "1" },
        // The file keeps its mode (POSIX only: Windows has no mode bits).
        .{ "expr {!$::modes || [file attributes $::f -permissions] eq \"00600\"}", "1" },
        .{ "llength [glob -nocomplain -directory $::dir -types hidden *.ztk-save]", "0" },
        // An error of -write leaves the file and deletes the new file.
        .{ "set ::text fail; catch {doc save} m; set m", "disk full" },
        .{ "set c [open $::f]; set s [read $c]; close $c; set s", "second" },
        .{ "llength [glob -nocomplain -directory $::dir -types hidden *.ztk-save]", "0" },
        // revert reads the file again; a modified document asks first.
        .{ "set ::text changed; doc modified 1; proc tk_messageBox args { return cancel }; doc revert", "0" },
        .{ "set ::text", "changed" },
        .{ "proc tk_messageBox args { return ok }; doc revert", "1" },
        .{ "list $::text [doc modified]", "second 0" },
        .{ "ztk::document create d2 -window {}; catch {d2 revert} m; set m", "document \"d2\" has no file to revert to" },
    });
}

test "document: autosave writes a recovery file, and recover opens it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try h.it.allow(@backingInt(ztcl.interp.Capability.channels));
    h.it.fs.host = true;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const n = try tmp.dir.realPath(t.io, &buf);
    const dir = buf[0..n];
    h.app.io = t.io;
    h.app.desktop_data = dir;
    const a = t.allocator;
    const set_dir = try std.fmt.allocPrint(a, "set ::dir {{{s}}}", .{dir});
    defer a.free(set_dir);
    try expectEvals(&h, &.{
        .{ set_dir, dir },
        .{
            \\set ::text {}
            \\# No other program writes the file, so no question comes. With
            \\# the real dialog, a wrong question waits for ever (ztk#2475).
            \\set ::asked {}
            \\proc tk_messageBox args { lappend ::asked [dict get $args -message]; return no }
            \\proc wr {path} { set c [open $path w]; puts -nonewline $c $::text; close $c }
            \\proc rd {path} { set c [open $path]; set ::text [read $c]; close $c; lappend ::reads $path }
            \\proc wait {ms} { after $ms {set ::tick 1}; vwait ::tick }
            \\proc files {} { lsort [glob -nocomplain -tails -directory [file join $::dir recovery] *] }
            \\proc make {path} { ztk::document create [incr ::n; set n doc$::n] -window {} -read rd -write wr -autosave 2 }
            \\ztk::documents configure -opencommand make -newcommand make
            \\make {}
            \\set ::f [file join $::dir note.txt]
            \\set c [open $::f w]; puts -nonewline $c saved; close $c
            \\doc1 open $::f
            ,
            "1",
        },
        .{ "doc1 cget -autosave", "2" },
        // No write before the time, and no write of a document that is not modified.
        .{ "wait 3000; files", "" },
        .{ "set ::text edited; doc1 modified 1; wait 1000; files", "" },
        .{ "wait 1500; files", "doc-1.info doc-1.txt" },
        .{ "set c [open [file join $::dir recovery doc-1.txt]]; set s [read $c]; close $c; set s", "edited" },
        // The files of this run are not listed.
        .{ "ztk::documents recover", "" },
        // A save point deletes the files.
        .{ "doc1 save; files", "" },
        .{ "doc1 modified 1; wait 2500; files", "doc-1.info doc-1.txt" },
        // A crash leaves the files: here the command goes with no clean close.
        .{ "rename doc1 {}; files", "" },
        .{ "make {}; doc2 open $::f; set ::text crash; doc2 modified 1; wait 2500; files", "doc-1.info doc-1.txt" },
        .{ "catch {doc2 configure -autosave x} m; set m", "bad autosave \"x\": must be a count of seconds" },
        .{ "catch {ztk::documents recover /nope} m; set m", "no recovery file \"/nope\"" },
    });
    // The files of another run: the record is not owned by a document.
    const doc2 = @import("../document.zig").find(&h.it, "doc2").?;
    a.free(doc2.rec_base);
    a.free(doc2.rec_data);
    doc2.rec_base = &.{};
    doc2.rec_data = &.{};
    try expectEvals(&h, &.{
        .{ "set l [ztk::documents recover]; list [llength $l] [expr {[dict get [lindex $l 0] path] eq $::f}] [file tail [dict get [lindex $l 0] file]]", "1 1 doc-1.txt" },
        // recover FILE makes a document with -opencommand and reads the file.
        .{ "set ::text {}; set d [ztk::documents recover [dict get [lindex $l 0] file]]; list $d $::text [expr {[$d path] eq $::f}] [$d modified]", "doc3 crash 1 1" },
        .{ "ztk::documents recover", "" },
        .{ "doc3 save; list [files] [ztk::documents recover]", "{} {}" },
        .{ "set ::asked", "" },
    });
}

/// The systems where `ztcl::watch` gives the event of a write some ms
/// after it: macOS and Windows.
const late_events = switch (@import("builtin").os.tag) {
    .macos, .windows => true,
    else => false,
};

test "document: a late event of an own save asks nothing (ztk#2475)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try h.it.allow(@backingInt(ztcl.interp.Capability.channels));
    h.it.fs.host = true;
    h.app.io = t.io;
    // The events of the watch come late here, as in the test below.
    h.head.real_clock = late_events;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const n = try tmp.dir.realPath(t.io, &buf);
    const a = t.allocator;
    const set_dir = try std.fmt.allocPrint(a, "set ::dir {{{s}}}", .{buf[0..n]});
    defer a.free(set_dir);
    try expectEvals(&h, &.{
        .{ set_dir, buf[0..n] },
        .{
            \\set ::f [file join $::dir note.txt]
            \\proc put {text} { set c [open $::f w]; puts -nonewline $c $text; close $c }
            \\proc rd {path} { set c [open $path]; set ::text [read $c]; close $c }
            \\proc wait {ms} { after $ms {set ::tick 1}; vwait ::tick }
            \\set ::asked {}
            \\proc tk_messageBox args { lappend ::asked [dict get $args -message]; return yes }
            \\put one
            \\ztk::document create doc -window {} -read rd -write put
            \\doc open $::f
            ,
            "1",
        },
        // Events that name the file, long after its last write: it is the
        // same file as before.
        .{ "wait 4000; file rename $::f $::f.x; file rename $::f.x $::f; wait 2500; list $::text $::asked", "one {}" },
        // A write of the same size in the same second is a change.
        .{ "put two; wait 2500; list $::text [llength $::asked]", "two 1" },
    });
}

test "document: a change of the file on disk sends an event, or asks to reload" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try h.it.allow(@backingInt(ztcl.interp.Capability.channels));
    h.it.fs.host = true;
    // FSEvents of macOS and ReadDirectoryChangesW of Windows give an
    // event some ms after the write, where inotify has it at once: the
    // waits of the test use real time there, so the events come before
    // the checks of the file (ztk#2608).
    h.head.real_clock = late_events;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const n = try tmp.dir.realPath(t.io, &buf);
    const a = t.allocator;
    const set_dir = try std.fmt.allocPrint(a, "set ::dir {{{s}}}", .{buf[0..n]});
    defer a.free(set_dir);
    try expectEvals(&h, &.{
        .{ set_dir, buf[0..n] },
        .{
            \\set ::f [file join $::dir note.txt]
            \\proc put {text} { set c [open $::f w]; puts -nonewline $c $text; close $c }
            \\proc wr {path} { set c [open $path w]; puts -nonewline $c $::text; close $c }
            \\proc rd {path} { set c [open $path]; set ::text [read $c]; close $c }
            \\proc wait {ms} { after $ms {set ::tick 1}; vwait ::tick }
            \\put one
            \\ztk::document create doc -read rd -write wr
            \\doc open $::f
            \\set ::text
            ,
            "one",
        },
        // An own save changes nothing.
        .{ "set ::text two; doc save; wait 2500; list $::text [doc modified]", "two 0" },
        // No binding: the question; yes reloads.
        .{ "set ::asked {}; proc tk_messageBox args { lappend ::asked [dict get $args -message]; return yes }; put three!; wait 2500; list $::text [doc modified] $::asked", "three! 0 {{The file note.txt changed on disk. Reload it?}}" },
        // No: the document stays modified.
        // No: the document stays modified. The same size in the same second
        // keeps the stamp: the event of the watch tells the change.
        .{ "proc tk_messageBox args { return no }; wait 3500; put four!; wait 2500; list $::text [doc modified]", "three! 1" },
        .{ "set ::text five; doc save; doc modified", "0" },
        // With a binding, the event, with the path as its data.
        .{ "set ::ev {}; bind . <<DocumentChanged>> {lappend ::ev changed [string equal %d $::f]}; bind . <<DocumentDeleted>> {lappend ::ev deleted}; put six!!; wait 2500; list $::ev $::text", "{changed 1} five" },
        .{ "file delete $::f; wait 2500; set ::ev", "changed 1 deleted" },
        // With no binding, a deleted file marks the document.
        .{ "bind . <<DocumentDeleted>> {}; put back; doc open $::f; file delete $::f; wait 2500; doc modified", "1" },
    });
}

test "document: the mark of a change on macOS is -modified, not a star" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectEvals(&h, &.{
        .{ "set ::ztk::priv::windowingsystem aqua; ztk::document create doc -app Vector", "doc" },
        .{ "doc modified 1; list [wm title .] [wm attributes . -modified]", "{Untitled - Vector} 1" },
        .{ "doc modified 0; wm attributes . -modified", "0" },
    });
}

test "document: the type goes to -read and -write, saveas changes it, and export" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{
            \\ztk::documents configure -types {{name Vector ext ztv role editor} {name Text ext {txt text} role editor} {name PDF ext pdf role none} {name Image ext png role viewer}}
            \\set ::log {}
            \\proc rd {path type} { lappend ::log [list read $path $type] }
            \\proc wr {path type} { lappend ::log [list write $path $type] }
            \\proc tk_getSaveFile {args} { set ::dlg [list [dict get $args -filetypes] [dict get $args -initialfile]]; return $::answer }
            \\ztk::document create doc -read rd -write wr -type Text
            \\doc cget -type
            ,
            "Text",
        },
        .{ "doc open /w/a.ztv; list [doc cget -type] $::log", "Vector {{read /w/a.ztv Vector}}" },
        // saveas lists the editor types, the type of the document first.
        .{ "set ::log {}; set ::answer /w/b.txt; list [doc saveas] [doc cget -type] $::log [lindex $::dlg 0]", "1 Text {{write /w/b.txt Text}} {{Vector .ztv} {Text {.txt .text}}}" },
        .{ "set ::log {}; set ::answer /w/b.zip; list [doc saveas] [doc cget -type] $::log", "1 Text {{write /w/b.zip Text}}" },
        // export keeps the path, the type, and the modified state.
        .{ "doc modified 1; set ::log {}; list [doc export PDF /w/c.pdf] $::log [doc path] [doc cget -type] [doc modified]", "1 {{write /w/c.pdf PDF}} /w/b.zip Text 1" },
        .{ "set ::log {}; set ::answer /w/d.pdf; list [doc export] $::log $::dlg", "1 {{write /w/d.pdf PDF}} {{{Vector .ztv} {Text {.txt .text}} {PDF .pdf}} b}" },
        .{ "set ::answer /w/e.pdf; doc export PDF; set ::dlg", "{{PDF .pdf}} b.pdf" },
        .{ "set ::answer {}; doc export", "0" },
        .{ "catch {doc export Image /w/f.png} m; set m", "no document type \"Image\" to export" },
        .{ "catch {doc export {} /w/f.zip} m; set m", "no document type for \"/w/f.zip\"" },
        .{ "catch {doc export a b c} m; set m", "wrong # args: should be \"doc export ?type? ?path?\"" },
        // A document with no type gets the path alone.
        .{ "proc rd1 {path} { lappend ::log [list read1 $path] }; ztk::document create d2 -read rd1 -window {}; set ::log {}; d2 open /w/x.dat; set ::log", "{read1 /w/x.dat}" },
    });
}

test "documents: an app with one window keeps its document after a cancel or an error of open" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try expectEvals(&h, &.{
        .{
            \\set ::log {}
            \\proc rd {path} { if {[string match *bad* $path]} { error "bad file" }; lappend ::log [list read $path] }
            \\ztk::document create one -read rd
            \\ztk::documents configure -opencommand {apply {path { return one }}}
            \\one modified 1
            \\proc tk_messageBox args { return cancel }
            \\list [ztk::documents open /w/a.dat] [info commands one] [one modified]
            ,
            "{} one 1",
        },
        .{ "proc tk_messageBox args { return no }; list [ztk::documents open /w/b.dat] [one path] $::log", "one /w/b.dat {{read /w/b.dat}}" },
        .{ "list [catch {ztk::documents open /w/bad.dat} m] $m [info commands one] [one path]", "1 {bad file} one /w/b.dat" },
    });
}

test "document: a create whose wm fails gives the close button back" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("rename wm wm0; proc wm args { set r [uplevel 1 wm0 $args]; if {[lindex $args 0] eq {protocol} && [llength $args] == 4} {error boom}; return $r }");
    try t.expectEqualStrings("1 boom", try h.eval("list [catch {ztk::document create d} m] $m"));
    try t.expectEqualStrings("", try h.eval("wm0 protocol . WM_DELETE_WINDOW"));
}
