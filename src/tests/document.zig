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

const setup =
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
    try t.expectEqualStrings("bad option \"print\": must be close, cget, configure, destroy, modified, new, open, path, save, or saveas", try h.evalError("d5 print"));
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
