//! Tests of the groups of a canvas (`src/canvas/groups.zig`, ztk#1243):
//! the tree in display order, the Tk commands with a group, `pick
//! -group`, the records of `changes`, and `history`. The random test
//! keeps its own model of the tree as lists of children in Tcl, and
//! compares the display order and each parent with it after each command,
//! then undoes and redoes each step.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn expectAll(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = h.eval(c[0]) catch |e| {
            std.debug.print("script {s} failed: {s}\n", .{ c[0], h.it.str(h.it.result) catch "?" });
            return e;
        };
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

/// Each script must fail with its message and leave the order, the
/// parents, and the tags of each item as they were.
fn expectErrors(h: *Harness, cases: []const [2][]const u8) !void {
    const state = "list [.c find all] [lmap i [.c find all] {list [.c group parent $i] [.c gettags $i] [.c coords $i]}]";
    const was = try t.allocator.dupe(u8, try h.eval(state));
    defer t.allocator.free(was);
    for (cases) |c| {
        const got = h.evalError(c[0]) catch |e| {
            std.debug.print("script {s} gave no error\n", .{c[0]});
            return e;
        };
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
        try t.expectEqualStrings(was, try h.eval(state));
    }
}

test "canvas groups: create, the tree, and the Tk commands with a group" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // 1 and 6 are at the top, 2 holds 3 and 4, and 4 holds 5.
    _ = try h.eval("canvas .c -closeenough 0; .c create rectangle 0 0 10 10 -tags {low x}; .c create group -tags house; .c create rectangle 20 20 30 30 -fill red -parent house; .c create group -parent 2 -tags inner; .c create oval 40 40 60 60 -fill red -parent inner -tags x; .c create line 0 0 5 5 -tags top");
    try expectAll(&h, &.{
        .{ ".c find all", "1 2 3 4 5 6" },
        .{ "list [.c type 2] [.c coords 2] [.c itemcget 2 -tags] [.c itemcget 2 -state]", "group {} house {}" },
        .{ ".c itemconfigure 2", "{-state {} {} {} {}} {-tags {} {} {} house}" },
        .{ "list [.c group children 2] [.c group descendants 2] [.c group children 4]", "{3 4} {3 4 5} 5" },
        .{ "lmap i {1 2 3 4 5 6 nothing} {.c group parent $i}", "{} {} 2 2 4 {} {}" },
        // A tag of a group does not go to its items.
        .{ "list [.c find withtag house] [.c find withtag x] [.c find withtag {x && !low}]", "2 {1 5} 5" },
        .{ "list [.c find above 2] [.c find above 4] [.c find below 4] [.c find below 3] [.c find above 5]", "3 5 3 2 6" },
        // The searches by place give the items, and never a group.
        .{ "list [.c find overlapping 0 0 100 100] [.c find enclosed 0 0 100 100] [.c find closest 21 21]", "{1 3 5 6} {3 5} 3" },
        .{ "list [.c bbox 2] [.c bbox 4] [.c bbox 2 4] [string equal [.c bbox all] [.c bbox 1 3 5 6]]", "{19 19 61 61} {39 39 61 61} {19 19 61 61} 1" },
        .{ ".c itemconfigure 3 -state hidden; .c bbox house", "39 39 61 61" },
        .{ ".c itemconfigure 3 -state normal; .c create group -tags empty; list [.c bbox empty] [.c group children empty] [.c group descendants empty]", "{} {} {}" },
        // pick: the leaf, or the top group.
        .{ "list [.c pick 50 50] [.c pick 50 50 -group] [.c pick 25 25 -group] [.c pick 0 5 -group] [.c pick 90 90 -group]", "5 2 2 1 {}" },
        .{ ".c create rectangle 45 45 55 55 -fill blue -parent house; list [.c pick 50 50 -all] [.c pick 50 50 -all -group]", "{8 5} 2" },
        .{ ".c create rectangle 45 45 55 55 -fill blue; list [.c pick 50 50 -all] [.c pick 50 50 -all -group]", "{9 8 5} {9 2}" },
        // A script that moves each item gives the groups no coordinates.
        .{ ".c delete 8 9; .c move all 1 1; .c scale all 0 0 1 1; list [.c coords 3] [.c coords 2]", "{21.0 21.0 31.0 31.0} {}" },
        .{ ".c moveto all 0 0; .c bbox all", "0 0 63 63" },
        // A delete takes the items under the group.
        .{ ".c delete house; list [.c find all] [.c type 5]", "{1 6 7} {}" },
        // -parent takes a tag, and an empty value is the top.
        .{ ".c create line 0 0 1 1 -parent {}; .c create line 0 0 1 1 -parent empty -tags a -width 2; list [.c find all] [.c group parent 11] [.c itemcget 11 -width]", "{1 6 7 11 10} 7 2.0" },
        .{ ".c bulk create rectangle {0 0 1 1 2 2 3 3 4 4 5 5} -parent empty", "12 14" },
        .{ "list [.c find all] [.c group children empty]", "{1 6 7 11 12 13 14 10} {11 12 13 14}" },
        .{ ".c bulk create text {0 0 1 1} -parent empty -text a; .c group children empty", "11 12 13 14 15 16" },
        // The value of an option can be the word -parent.
        .{ ".c itemcget [.c create text 0 0 -text -parent -parent empty] -text", "-parent" },
        .{ "update; .c create g; .c type 18", "group" },
    });
    try expectErrors(&h, &.{
        .{ ".c create group 1 2", "wrong # coordinates: expected 0, got 2" },
        .{ ".c create group -fill red", "unknown option \"-fill\"" },
        .{ ".c create group -transform {1 0 0 1 0 0}", "unknown option \"-transform\"" },
        .{ ".c create line 0 0 1 1 -parent nothing", "\"nothing\" is not a group" },
        .{ ".c create line 0 0 1 1 -parent 1", "\"1\" is not a group" },
        .{ ".c create line 0 0 1 1 -parent", "value for \"-parent\" missing" },
        .{ ".c create line 0 0 1 1 -parent empty -fill nosuch", "unknown color name \"nosuch\"" },
        .{ ".c coords empty 1 2", "wrong # coordinates: expected 0, got 2" },
        .{ ".c itemconfigure empty -fill red", "unknown option \"-fill\"" },
        .{ ".c transform all translate 1 1", "item 7 is a group: a group has no transform" },
        .{ ".c bulk create group {0 0}", "bulk create does not make group items" },
        .{ ".c index empty end", "can't find an indexable item \"empty\"" },
    });
}

test "canvas groups: group add, remove, and ungroup" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\proc mk {} {
        \\    .c delete all
        \\    foreach n {a b c d e f} {set ::$n [.c create line 0 0 1 1 -tags $n]}
        \\    foreach n {g h} {set ::$n [.c create group -tags $n]}
        \\}
        \\proc tree {{ids {}}} {
        \\    set out {}
        \\    foreach i [.c find all] {
        \\        set p [.c group parent $i]
        \\        lappend out [lindex [.c gettags $i] 0][expr {$p eq "" ? "" : ":[lindex [.c gettags $p] 0]"}]
        \\    }
        \\    return $out
        \\}
        \\mk
    );
    try expectAll(&h, &.{
        .{ "tree", "a b c d e f g h" },
        .{ ".c group add g {b||d}; tree", "a c e f g b:g d:g h" },
        .{ ".c group add g a; tree", "c e f g b:g d:g a:g h" },
        .{ ".c group add g {c||e} -above b; tree", "f g b:g c:g e:g d:g a:g h" },
        .{ ".c group add g f -below b; tree", "g f:g b:g c:g e:g d:g a:g h" },
        // A reference that also moves goes with the others.
        .{ ".c group add g {c||d} -above c; tree", "g f:g b:g c:g d:g e:g a:g h" },
        .{ ".c group add g {f||a} -below f; tree", "g f:g a:g b:g c:g d:g e:g h" },
        .{ ".c group add h g; tree", "h g:h f:g a:g b:g c:g d:g e:g" },
        // A reference deeper in the group names the child that holds it.
        .{ ".c group remove f; tree", "h g:h a:g b:g c:g d:g e:g f:h" },
        .{ ".c group add h f -below c; tree", "h f:h g:h a:g b:g c:g d:g e:g" },
        .{ ".c group remove {a||b||f}; tree", "h g:h c:g d:g e:g a:h b:h f" },
        // A group and its item: the item goes with the group.
        .{ ".c group remove {g||c}; tree", "h a:h b:h g c:g d:g e:g f" },
        .{ ".c group add h g -above a; .c group ungroup g; tree", "h a:h c:h d:h e:h b:h f" },
        .{ ".c group ungroup h; tree", "a c d e b f" },
        .{ ".c group remove all; tree", "a c d e b f" },
        .{ "mk; .c group add g h; .c group add h a; .c group add g h; tree", "b c d e f g h:g a:h" },
        .{ ".c group add g nothing; .c group remove nothing; tree", "b c d e f g h:g a:h" },
    });
    // A cycle changes nothing: a group into itself, into an item under it,
    // and with an item before it that could move.
    try expectAll(&h, &.{
        .{ "lmap s {{group add g g} {group add h g} {group add h {b||g}} {group add g all}} {catch {.c {*}$s} m; string map [list $g G $h H] $m}", "{can't put item G into group G: it is the group or holds it} {can't put item G into group H: it is the group or holds it} {can't put item G into group H: it is the group or holds it} {can't put item G into group G: it is the group or holds it}" },
        .{ "tree", "b c d e f g h:g a:h" },
    });
    try expectErrors(&h, &.{
        .{ ".c group", "wrong # args: should be \".c group subcommand ?arg ...?\"" },
        .{ ".c group flip", "bad group subcommand \"flip\": must be add, children, descendants, parent, remove, or ungroup" },
        .{ ".c group add g", "wrong # args: should be \".c group add group tagOrId ?-above tagOrId? ?-below tagOrId?\"" },
        .{ ".c group add a b", "\"a\" is not a group" },
        .{ ".c group add g b -over h", "bad option \"-over\": must be -above or -below" },
        .{ ".c group add g b -above", "value for \"-above\" missing" },
        .{ ".c group children", "wrong # args: should be \".c group children group\"" },
        .{ ".c group descendants a", "\"a\" is not a group" },
        .{ ".c group parent", "wrong # args: should be \".c group parent tagOrId\"" },
        .{ ".c group remove", "wrong # args: should be \".c group remove tagOrId\"" },
        .{ ".c group ungroup b", "\"b\" is not a group" },
    });
    try expectAll(&h, &.{
        .{ "catch {.c group add g b -above c} m; string map [list $g G] $m", "\"c\" doesn't match an item of group G" },
    });
}

test "canvas groups: raise and lower stay in the group, or follow the reference" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\proc tree {} {
        \\    set out {}
        \\    foreach i [.c find all] {
        \\        set p [.c group parent $i]
        \\        lappend out [lindex [.c gettags $i] 0][expr {$p eq "" ? "" : ":[lindex [.c gettags $p] 0]"}]
        \\    }
        \\    return $out
        \\}
        \\proc mk {} {
        \\    .c delete all
        \\    .c create line 0 0 1 1 -tags a
        \\    .c create group -tags g
        \\    foreach n {b c d} {.c create line 0 0 1 1 -tags $n -parent g}
        \\    .c create group -tags k -parent g
        \\    .c create line 0 0 1 1 -tags e -parent k
        \\    .c create line 0 0 1 1 -tags f
        \\    return
        \\}
        \\proc do args {mk; .c {*}$args; tree}
    );
    try expectAll(&h, &.{
        .{ "mk; tree", "a g b:g c:g d:g k:g e:k f" },
        .{ "do raise b", "a g c:g d:g k:g e:k b:g f" },
        .{ "do lower k", "a g k:g e:k b:g c:g d:g f" },
        .{ "do raise g", "a f g b:g c:g d:g k:g e:k" },
        .{ "do lower g", "g b:g c:g d:g k:g e:k a f" },
        .{ "do raise {b||a||c}", "g d:g k:g e:k b:g c:g f a" },
        .{ "do lower {e||f||d}", "f a g d:g b:g c:g k:g e:k" },
        .{ "do raise all", "a g b:g c:g d:g k:g e:k f" },
        // The reference is in the same group.
        .{ "do raise b c", "a g c:g b:g d:g k:g e:k f" },
        .{ "do lower d b", "a g d:g b:g c:g k:g e:k f" },
        // The child of the group that holds the reference.
        .{ "do raise b e", "a g c:g d:g k:g e:k b:g f" },
        .{ "do raise a c", "g b:g c:g d:g k:g e:k a f" },
        .{ "do lower f e", "a f g b:g c:g d:g k:g e:k" },
        // The group of the item does not hold the reference.
        .{ "do raise b a", "a b g c:g d:g k:g e:k f" },
        .{ "do lower e c", "a g b:g e:g c:g d:g k:g f" },
        // The reference is in the item that moves.
        .{ "do raise g e", "a g b:g c:g d:g k:g e:k f" },
        .{ "do raise k k", "a g b:g c:g d:g k:g e:k f" },
        // More than one item, with a reference that also moves.
        .{ "do raise {b||d} d", "a g c:g b:g d:g k:g e:k f" },
        .{ "do lower {c||k} c", "a g b:g c:g k:g e:k d:g f" },
        .{ "do raise {a||f} f", "g b:g c:g d:g k:g e:k a f" },
        .{ "do raise {a||e||f} b", "g b:g e:g c:g d:g k:g a f" },
        .{ "do raise all b", "a g b:g c:g d:g k:g e:k f" },
        .{ "mk; catch {.c raise a nothing} m; list $m [tree]", "{tagOrId \"nothing\" doesn't match any items} {a g b:g c:g d:g k:g e:k f}" },
        // Layers: a group is in one layer with its items.
        .{ "mk; .c layer create top; .c create line 0 0 1 1 -tags z; .c create line 0 0 1 1 -tags y -parent g; list [tree] [.c layer of y]", "{a g b:g c:g d:g k:g e:k y:g f z} default" },
        .{ ".c layer set g top; list [tree] [lmap t {a g e y z} {.c layer of $t}]", "{a f z g b:g c:g d:g k:g e:k y:g} {default top top top top}" },
        .{ ".c raise {c||f} a; list [tree] [.c layer of c]", "{a f c z g b:g d:g k:g e:k y:g} default" },
        .{ ".c lower g; tree", "a f c g b:g d:g k:g e:k y:g z" },
        .{ ".c layer set {k||d} default; tree", "a f c d k e:k g b:g y:g z" },
        .{ ".c layer delete top; tree", "a f c d k e:k" },
    });
}

test "canvas groups: changes and history of the tree" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c history on; .c changes on; .c create line 0 0 1 1; .c create line 0 0 2 2; .c create group -tags g; .c create oval 0 0 9 9 -parent g -fill red; .c history mark make; .c changes get");
    try expectAll(&h, &.{
        .{ "lsearch -all -inline -index 0 [.c history get 0] group", "{group 4 0 3}" },
        .{ ".c group add g 1; .c history mark add; list [.c changes get] [.c history get 1] [.c find all]", "{{1 group}} {{group 1 0 3} {order 1 0 4}} {2 3 4 1}" },
        .{ ".c raise 4; .c raise 4 2; .c history mark raise; list [.c changes get] [.c find all] [.c history get 2]", "{{4 order} {4 group}} {2 4 3 1} {{group 4 3 0} {order 4 3 2}}" },
        .{ ".c group ungroup g; .c history mark un; list [.c changes get] [.c find all]", "{{1 group} {3 delete}} {2 4 1}" },
        .{ ".c history undo; list [.c find all] [.c group children 3] [.c gettags 3]", "{2 4 3 1} 1 g" },
        .{ ".c history undo; list [.c find all] [.c group children 3]", "{2 3 4 1} {4 1}" },
        .{ ".c history undo; list [.c find all] [.c group children 3]", "{1 2 3 4} 4" },
        .{ ".c history undo; .c find all", "" },
        .{ ".c history redo; list [.c find all] [.c group children 3] [.c itemcget 4 -fill]", "{1 2 3 4} 4 red" },
        .{ ".c history redo; .c history redo; list [.c find all] [.c group children 3]", "{2 4 3 1} 1" },
        .{ ".c history redo; list [.c find all] [.c type 3]", "{2 4 1} {}" },
        // A delete of a group comes back with each item in its place, and
        // each one is a record.
        .{ ".c history clear; .c delete all; .c create group -tags g; foreach i {1 2 3} {.c create line 0 0 $i $i -parent g}; .c create group -parent g -tags k; .c create line 0 0 9 9 -parent k; .c create line 0 0 5 5; .c history mark a; .c changes get; set was [list [.c find all] [.c group children g] [.c group children k]]", "{5 6 7 8 9 10 11} {6 7 8 9} 10" },
        .{ ".c delete g; .c history mark b; list [.c changes get] [.c find all]", "{{5 delete} {6 delete} {7 delete} {8 delete} {9 delete} {10 delete}} 11" },
        .{ ".c history undo; expr {$was eq [list [.c find all] [.c group children g] [.c group children k]]}", "1" },
        .{ ".c history redo; .c history undo; expr {$was eq [list [.c find all] [.c group children g] [.c group children k]]}", "1" },
        // A step of more than one command.
        .{ ".c create group -tags n; .c addtag m withtag 6; .c addtag m withtag 11; .c group add n m; .c move 6 5 5; .c group add n g; .c history mark many; list [.c find all] [.c group children n]", "{12 6 11 5 7 8 9 10} {6 11 5}" },
        .{ ".c history undo; list [expr {$was eq [list [.c find all] [.c group children g] [.c group children k]]}] [.c coords 6]", "1 {0.0 0.0 1.0 1.0}" },
        .{ ".c history redo; list [.c find all] [.c group children n] [.c coords 6]", "{12 6 11 5 7 8 9 10} {6 11 5} {5.0 5.0 6.0 6.0}" },
        // A move of a group alone changes no coordinates: no record.
        .{ ".c changes get; .c move n 1 1; .c changes get", "" },
        // A group that fails leaves no step, so a redo deletes no item.
        .{ ".c history clear; catch {.c group add k n}; .c history mark x; .c history steps", "{} 0" },
        // Changes of one item in a row share a record. With a change of
        // another item between them, each one has its own.
        .{ ".c history clear; .c delete all; .c history mark none; set a [.c create line 0 0 1 1]; .c move $a 1 1; .c raise $a; .c history mark one; llength [.c history get 1]", "1" },
        .{ "set b [.c create line 0 0 1 1]; .c create line 0 0 1 1; .c history mark two; set was [.c find all]; .c raise $a; .c raise $b; .c raise $a; .c history mark three; set now [.c find all]; .c history undo; set undone [.c find all]; .c history redo; list [llength [.c history get 3]] [expr {$undone eq $was}] [expr {[.c find all] eq $now}]", "3 1 1" },
    });
}

// Each command runs on the canvas and on a model of the tree, which is a
// list of the children of each group and does each command with lists.
const model =
    \\canvas .c
    \\.c history on
    \\proc r {n} {expr {int(rand() * $n)}}
    \\proc flat {} {
    \\    # The display order of the model, with a list in place of a recursion.
    \\    set todo $::kids(0)
    \\    set out {}
    \\    set k 0
    \\    set stack [list $todo 0]
    \\    while {[llength $stack]} {
    \\        set l [lindex $stack end-1]
    \\        set k [lindex $stack end]
    \\        if {$k >= [llength $l]} {
    \\            set stack [lrange $stack 0 end-2]
    \\            continue
    \\        }
    \\        lset stack end [expr {$k + 1}]
    \\        set x [lindex $l $k]
    \\        lappend out $x
    \\        if {[info exists ::kids($x)]} {lappend stack $::kids($x) 0}
    \\    }
    \\    return $out
    \\}
    \\proc held {x g} {
    \\    while {$x != 0} {if {$x == $g} {return 1}; set x $::up($x)}
    \\    return 0
    \\}
    \\proc topsof {l} {
    \\    foreach x $l {set in($x) 1}
    \\    set out {}
    \\    foreach x $l {
    \\        set p $::up($x)
    \\        while {$p != 0 && ![info exists in($p)]} {set p $::up($p)}
    \\        if {$p == 0} {lappend out $x}
    \\    }
    \\    return $out
    \\}
    \\proc without {l gone} {
    \\    foreach x $gone {set in($x) 1}
    \\    lmap x $l {if {[info exists in($x)]} continue; set x}
    \\}
    \\# Puts L into P next to the child C, or at an end.
    \\proc put {l p c up} {
    \\    set old $::kids($p)
    \\    foreach x $l {set q $::up($x); if {$q != $p} {set ::kids($q) [without $::kids($q) [list $x]]}}
    \\    set keep [without $old $l]
    \\    if {$c eq ""} {
    \\        set at [expr {$up ? [llength $keep] : 0}]
    \\    } else {
    \\        set at [llength [without [lrange $old 0 [lsearch -exact $old $c]-1] $l]]
    \\        if {$up && $c ni $l} {incr at}
    \\    }
    \\    set ::kids($p) [linsert $keep $at {*}$l]
    \\    foreach x $l {set ::up($x) $p}
    \\}
    \\proc restack {l ref up} {
    \\    if {$ref eq ""} {
    \\        foreach x $l {lappend by($::up($x)) $x}
    \\        foreach p [array names by] {put $by($p) $p "" $up}
    \\        return
    \\    }
    \\    set x $ref
    \\    while {$x != 0} {set chain($::up($x)) $x; set x $::up($x)}
    \\    foreach x [topsof $l] {
    \\        set p $::up($x)
    \\        if {![info exists chain($p)]} {set p $::up($ref)}
    \\        lappend by($p) $x
    \\    }
    \\    foreach p [array names by] {put $by($p) $p $chain($p) $up}
    \\}
    \\proc some {n} {
    \\    set all [flat]
    \\    for {set k 0} {$k < $n} {incr k} {set in([lindex $all [r [llength $all]]]) 1}
    \\    lmap x $all {if {![info exists in($x)]} continue; set x}
    \\}
    \\proc agroup {} {
    \\    set l [without [array names ::kids] 0]
    \\    if {![llength $l]} {return ""}
    \\    lindex [lsort -integer $l] [r [llength $l]]
    \\}
    \\# An expression of the tags: an id in an expression is a tag.
    \\proc tagsof {l} {join [lmap x $l {string cat i $x}] ||}
    \\proc step {} {
    \\    set g [agroup]
    \\    set many [expr {[r 4] == 0 ? 1 + [r 30] : 1}]
    \\    set op [r 12]
    \\    if {$g eq ""} {set op 0}
    \\    switch $op {
    \\        0 - 1 {
    \\            set p [expr {$g eq "" || [r 3] == 0 ? 0 : $g}]
    \\            set x [.c create group -parent [expr {$p ? $p : ""}]]
    \\            .c addtag i$x withtag $x
    \\            lappend ::kids($p) $x; set ::kids($x) {}; set ::up($x) $p
    \\        }
    \\        2 - 3 {
    \\            set n [expr {1 + [r 40]}]
    \\            set c [string repeat "0 0 5 5 " $n]
    \\            lassign [.c bulk create rectangle $c -parent $g] a b
    \\            for {set x $a} {$x <= $b} {incr x} {lappend ::kids($g) $x; set ::up($x) $g; .c addtag i$x withtag $x}
    \\        }
    \\        4 - 5 {
    \\            set l [topsof [some $many]]
    \\            set bad 0
    \\            foreach x $l {if {[held $g $x]} {set bad 1}}
    \\            set opts {}
    \\            set c ""
    \\            set up 1
    \\            if {[r 2] && [llength $::kids($g)]} {
    \\                set c [lindex $::kids($g) [r [llength $::kids($g)]]]
    \\                set up [r 2]
    \\                set opts [list [expr {$up ? "-above" : "-below"}] $c]
    \\            }
    \\            set e [catch {.c group add $g [tagsof $l] {*}$opts} m]
    \\            if {$e != $bad} {error "add $g $l $opts: $m"}
    \\            if {!$bad} {put $l $g $c $up}
    \\        }
    \\        6 {
    \\            set l [lmap x [topsof [some $many]] {if {$::up($x) == 0} continue; set x}]
    \\            foreach x $l {set was($x) $::up($x); lappend by($::up($x)) $x}
    \\            if {[llength $l]} {.c group remove [tagsof $l]}
    \\            foreach q [array names by] {put $by($q) $::up($q) $q 1}
    \\        }
    \\        7 {
    \\            if {[r 3] == 0} {
    \\                .c group ungroup $g
    \\                set p $::up($g)
    \\                set at [lsearch -exact $::kids($p) $g]
    \\                set ::kids($p) [lreplace $::kids($p) $at $at {*}$::kids($g)]
    \\                foreach x $::kids($g) {set ::up($x) $p}
    \\                unset ::kids($g) ::up($g)
    \\            }
    \\        }
    \\        8 - 9 - 10 {
    \\            set l [some $many]
    \\            set up [r 2]
    \\            set ref [expr {[r 2] ? [lindex [flat] [r [llength [flat]]]] : ""}]
    \\            .c [expr {$up ? "raise" : "lower"}] [tagsof $l] {*}$ref
    \\            restack $l $ref $up
    \\        }
    \\        11 {
    \\            if {[r 3] == 0} {
    \\                set x [lindex [some 1] 0]
    \\                set gone [lmap y [flat] {if {![held $y $x]} continue; set y}]
    \\                if {[llength $gone] < 60} {
    \\                    .c delete $x
    \\                    set p $::up($x)
    \\                    set ::kids($p) [without $::kids($p) [list $x]]
    \\                    foreach y $gone {unset -nocomplain ::kids($y) ::up($y)}
    \\                }
    \\            }
    \\        }
    \\    }
    \\}
    \\proc state {} {list [.c find all] [lmap x [.c find all] {.c group parent $x}]}
    \\proc check {what} {
    \\    set all [flat]
    \\    if {[.c find all] ne $all} {error "$what: the order is\n[.c find all]\nand the model has\n$all"}
    \\    foreach x $all {
    \\        set p [.c group parent $x]
    \\        if {($p eq "" ? 0 : $p) != $::up($x)} {error "$what: item $x is in \"$p\", and the model has $::up($x)"}
    \\    }
    \\    set g [agroup]
    \\    if {$g ne ""} {
    \\        if {[.c group children $g] ne $::kids($g)} {error "$what: the children of $g are [.c group children $g]"}
    \\        set under [lmap x $all {if {$x == $g || ![held $x $g]} continue; set x}]
    \\        if {[.c group descendants $g] ne $under} {error "$what: the items under $g are [.c group descendants $g]"}
    \\    }
    \\}
    \\set kids(0) {}
;

test "canvas groups: random commands give the order of a model, and each step undoes and redoes" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(model);
    // More than 512 items, so that a run crosses chunks of the order, and
    // long runs move with a rotation.
    for ([_][:0]const u8{ "set seed 1243", "set seed 7", "set seed 99" }) |seed| {
        _ = try h.eval(".c delete all; .c history off; .c history clear; array unset kids; array unset up; set kids(0) {}");
        _ = try h.eval(seed);
        const got = h.eval(
            \\expr {srand($seed)}
            \\.c history off
            \\for {set k 0} {$k < 600} {incr k} {step; check $k}
            \\if {[llength [.c find all]] < 1100} {error "only [llength [.c find all]] items"}
            \\.c history on
            \\.c history clear
            \\set states [list [state]]
            \\for {set k 0} {$k < 40} {incr k} {
            \\    set n [.c history steps]
            \\    for {set n1 [expr {1 + [r 2] * [r 6]}]} {$n1 > 0} {incr n1 -1} {step}
            \\    .c history mark $k
            \\    if {[.c history steps] ne $n} {lappend states [state]}
            \\    check $k
            \\}
            \\set last [expr {[llength $states] - 1}]
            \\for {set round 0} {$round < 2} {incr round} {
            \\    for {set k $last} {$k > 0} {incr k -1} {
            \\        .c history undo
            \\        if {[state] ne [lindex $states $k-1]} {error "undo of step $k: [lindex [.c history steps] 0 $k-1]\n[.c find all]\nand it was\n[lindex $states $k-1 0]"}
            \\    }
            \\    for {set k 1} {$k <= $last} {incr k} {
            \\        .c history redo
            \\        if {[state] ne [lindex $states $k]} {error "redo of step $k\n[.c find all]\nand it was\n[lindex $states $k 0]"}
            \\    }
            \\}
            \\expr {$last > 20}
        ) catch |e| {
            std.debug.print("{s}\n", .{h.it.str(h.it.result) catch "?"});
            return e;
        };
        try t.expectEqualStrings("1", got);
    }
}

test "canvas groups: a tree of 20,000 levels uses no stack for its depth" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "canvas .c; pack .c; set p {}; for {set i 0} {$i < 20000} {incr i} {set p [.c create group -parent $p]}; .c create rectangle 5 5 20 20 -fill red -parent $p", "20001" },
        .{ "update; list [.c pick 10 10 -group] [.c bbox 1] [.c bbox all] [llength [.c group descendants 1]] [.c group children 1]", "1 {4 4 21 21} {4 4 21 21} 20000 2" },
        .{ "catch {.c group add 20000 1} m; set m", "can't put item 1 into group 20000: it is the group or holds it" },
        .{ ".c create line 0 0 1 1; .c raise 1; .c raise all; .c raise 10000 20002; list [.c find below 1] [.c group parent 10000] [.c find above 20002] [.c find above 20001]", "20001 {} 10000 1" },
        .{ ".c group ungroup 15000; .c group parent 15001", "14999" },
        .{ ".c delete all; .c find all", "" },
    });
}

test "canvas groups: a canvas with no item in a group keeps no tree, and a group changes no pixel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cv = @import("../canvas/canvas.zig");
    _ = try h.eval("canvas .c; pack .c; .c create rectangle 5 5 50 50 -fill red; .c create oval 20 20 90 90 -fill blue; update");
    const d = cv.dataOf(h.app.find(".c").?);
    try t.expectEqual(@as(usize, 0), d.parents.capacity());
    const before = try t.allocator.dupe(u8, try h.eval("image create photo p; .c image p; p data"));
    defer t.allocator.free(before);
    try t.expectEqualStrings(before, try h.eval("set g [.c create group]; .c group add $g {1||2}; update; .c image p; p data"));
    _ = try h.eval(".c delete all");
    try t.expectEqual(@as(usize, 0), d.parents.count());
}
