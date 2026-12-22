//! Tests of the scripts that a widget runs in the middle of a command: a
//! variable trace, a binding, a wrapped widget command, or the `-command`
//! of `dump`. Each script destroys or changes what the command still
//! uses. A use of freed memory stops the test or gives a wrong value, and
//! the testing allocator reports a leak and a double free. The expected
//! values are the output of `wish` 8.6.16, or of `wish` 9.1.0 for the entry
//! ids, for the same script. Where `wish` crashes, the value is the text
//! or the list that the script leaves.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// Runs a script in a new app and compares its result.
fn expectScript(tcl9: bool, script: []const u8, want: []const u8) !void {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    if (tcl9) try h.it.setTclVersion(.v9_1);
    try t.expectEqualStrings(want, try h.eval(script));
    try h.update();
    try t.expectEqualStrings("", h.err.items);
}

test "callback: a write trace that deletes the entry during menu add keeps its id out" {
    try expectScript(true,
        \\menu .m -tearoff 0
        \\trace add variable v write {.m delete 0 end;#}
        \\list [.m add checkbutton -label one -variable v -offvalue off] [.m index end]
    , "e001 {}");
}

test "callback: a read trace that deletes the entry during menu add writes no variable" {
    try expectScript(false,
        \\menu .m -tearoff 0
        \\trace add variable v read {.m delete 0 end; set z [string repeat Q 10];#}
        \\.m add checkbutton -label one -variable v -offvalue offoffoff
        \\list [.m type end] [info exists v]
    , "{} 0");
}

test "callback: menu invoke runs no read trace" {
    try expectScript(false,
        \\menu .m -tearoff 0
        \\set v 1
        \\.m add checkbutton -label one -variable v -onvalue onononon -offvalue offoffof
        \\trace add variable v read {.m delete 0 end;#}
        \\set r [.m invoke 0]
        \\trace remove variable v read {.m delete 0 end;#}
        \\list $r [.m index end] $v
    , "{} 0 onononon");
}

test "callback: menu invoke runs the -command of the entry whose variable has the trace" {
    try expectScript(false,
        \\menu .m -tearoff 0
        \\set log {}
        \\.m add checkbutton -label one -variable v -command {lappend log one}
        \\.m add command -label two -command {lappend log two}
        \\trace add variable v write {.m insert 0 command -label zero -command {lappend log zero};#}
        \\.m invoke 0
        \\set log
    , "one");
}

test "callback: the paint of a posted menu runs no read trace" {
    try expectScript(false,
        \\menu .m -tearoff 0
        \\set v 1
        \\.m add checkbutton -label one -variable v -onvalue onononon -offvalue offoffof
        \\.m add checkbutton -label two -variable v -onvalue onononon -offvalue offoffof
        \\trace add variable v read {.m delete 0 end;#}
        \\.m post 10 10
        \\update
        \\.m index end
    , "1");
}

test "callback: a write trace that deletes the entry during menu insert" {
    try expectScript(true,
        \\menu .m -tearoff 0
        \\trace add variable v write {.m delete 0 end;#}
        \\list [.m insert 0 checkbutton -label one -variable v] [.m index end]
    , "e001 {}");
}

test "callback: menu invoke runs no -command when its trace leaves no entry" {
    try expectScript(false,
        \\set log {}
        \\menu .m -tearoff 0
        \\.m add checkbutton -label a -variable v -command {lappend log a}
        \\.m add command -label z
        \\trace add variable v write {.m delete 0;#}
        \\.m invoke 0
        \\menu .n -tearoff 0
        \\.n add checkbutton -label b -variable w -command {lappend log b}
        \\trace add variable w write {.n delete 0;#}
        \\.n invoke 0
        \\set log
    , "a");
}

// `wish` stops with a segmentation fault here.
test "callback: a trace that adds an entry during menu add keeps the clones equal" {
    try expectScript(false,
        \\menu .m -tearoff 0
        \\menu .m.f -tearoff 0
        \\.m.f clone .c
        \\trace add variable v write {if {[.m.f index end] == 0} {.m.f add command -label X};#}
        \\.m.f add checkbutton -label C -variable v
        \\set r {}
        \\foreach m {.m.f .c} {
        \\    foreach i {0 1} {lappend r [$m entrycget $i -label]}
        \\}
        \\set r
    , "C X C X");
}
