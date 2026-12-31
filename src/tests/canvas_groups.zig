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
        .{ ".c moveto all 0 0; list [.c bbox 1] [.c bbox 2]", "{0 0 12 12} {20 20 62 62}" },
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
        // One of the items is at the end already: they keep their order.
        .{ "do raise {a||f}", "g b:g c:g d:g k:g e:k a f" },
        .{ "do lower {a||f}", "a f g b:g c:g d:g k:g e:k" },
        .{ "do raise {b||k}", "a g c:g d:g b:g k:g e:k f" },
        .{ "do lower {b||k}", "a g b:g k:g e:k c:g d:g f" },
        .{ "do raise {a||b||e||f||k}", "g c:g d:g b:g k:g e:k a f" },
        .{ "do lower {a||b||e||f||k}", "a f g b:g k:g e:k c:g d:g" },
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
        // The changes of an item in a step share a record.
        .{ ".c history clear; .c delete all; .c history mark none; set a [.c create line 0 0 1 1]; .c move $a 1 1; .c raise $a; .c history mark one; llength [.c history get 1]", "1" },
        .{ "set b [.c create line 0 0 1 1]; .c create line 0 0 1 1; .c history mark two; set was [.c find all]; .c raise $a; .c raise $b; .c raise $a; .c history mark three; set now [.c find all]; .c history undo; set undone [.c find all]; .c history redo; list [llength [.c history get 3]] [expr {$undone eq $was}] [expr {[.c find all] eq $now}]", "2 1 1" },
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
    \\            # Most of the items, or a few.
    \\            set l [some [expr {[r 8] == 0 ? 3 * [llength [flat]] : $many}]]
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

const groups = @import("../canvas/groups.zig");

/// Runs `script` and expects at most `most` steps of groups.zig: a count
/// of the work in place of a time.
fn expectWork(h: *Harness, most: u64, script: []const u8, want: []const u8) !void {
    const was = groups.work;
    try expectAll(h, &.{.{ script, want }});
    const n = groups.work - was;
    if (n > most) {
        std.debug.print("{s}\n{d} steps, at most {d}\n", .{ script, n, most });
        return error.TooMuchWork;
    }
}

test "canvas groups: a chain of 1,000 levels is the limit, and its commands do bounded work" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c; set p {}; for {set i 0} {$i < 1000} {incr i} {set p [.c create group -parent $p -tags in]}; .c create rectangle 5 5 20 20 -fill red -parent $p -tags in; .c dtag 1 in; .c create line 0 0 1 1 -tags top; update");
    try expectAll(&h, &.{
        .{ "list [.c pick 10 10 -group] [.c bbox 1] [llength [.c group descendants 1]] [.c group children 1]", "1 {4 4 21 21} 1000 2" },
        .{ "catch {.c create group -parent 1000} m; set m", "too many levels of groups: a canvas has at most 1000" },
        .{ "set g [.c create group]; catch {.c group add 1000 $g} m; list $m [.c group parent $g]", "{too many levels of groups: a canvas has at most 1000} {}" },
        .{ "catch {.c group add $g 1} m; list $m [.c group parent 1]", "{too many levels of groups: a canvas has at most 1000} {}" },
        .{ "catch {.c group add 1000 1} m; .c delete $g; set m", "can't put item 1 into group 1000: it is the group or holds it" },
        .{ ".c create line 0 0 1 1 -parent 1000 -tags in; .c delete 1005; .c find above 1001", "1002" },
    });
    try expectWork(&h, 20_000, ".c raise in; .c lower in; .c raise all; list [.c group parent 1000] [.c find below 1002]", "999 1001");
    try expectWork(&h, 40_000, ".c changes on; .c delete {*}[.c find withtag in] 1; set n [llength [.c changes get]]; .c changes off; list $n [.c find all]", "1001 1002");
    _ = try h.eval(".c delete all; .c history on; set p {}; for {set i 0} {$i < 900} {incr i} {set p [.c create group -parent $p]}; .c history mark make; set was [.c find all]");
    try expectWork(&h, 40_000, ".c delete [lindex $was 0]; .c history mark gone; .c find all", "");
    try expectWork(&h, 100_000, ".c history undo; expr {[.c find all] eq $was && [.c group parent [lindex $was 899]] == [lindex $was 898]}", "1");
    try expectWork(&h, 100_000, ".c history redo; .c find all", "");
    try expectAll(&h, &.{.{ ".c history undo; .c group ungroup [lindex $was 500]; list [llength [.c find all]] [expr {[.c group parent [lindex $was 501]] == [lindex $was 499]}]", "899 1" }});
}

test "canvas groups: many items find the edge of a layer with a search, and not a walk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // 3,000 items in the layer default, below 3,000 items of the layer
    // over, and a group so that the canvas has a tree.
    _ = try h.eval("canvas .c; .c create group -tags g; .c create line 0 0 1 1 -parent g; .c bulk create rectangle [string repeat {0 0 5 5 } 3000] -tags low; .c create line 0 0 1 1 -tags last; .c layer create over; .c bulk create rectangle [string repeat {0 0 5 5 } 3000] -tags high");
    try expectWork(&h, 150_000, ".c raise low; list [.c layer of low] [.c find above last] [expr {[lindex [.c find withtag low] 0] == [.c find above last]}]", "default 3 1");
    try expectWork(&h, 150_000, ".c lower low; .c find below g", "3002");
    try expectWork(&h, 200_000, ".c layer set low over; list [.c layer of low] [lindex [.c find all] end] [llength [.c layer items over]]", "over 3002 6000");
}

test "canvas: a command that fails leaves no record that deletes an item (ztk#2481)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\.c history on
        \\.c create line 0 0 10 10 -tags a
        \\.c create line 0 0 20 20 -tags b
        \\.c create group -tags g
        \\.c create oval 0 0 9 9 -parent g -tags in
        \\.c history mark make
        \\proc state {} {list [.c find all] [lmap i [.c find all] {list [.c group parent $i] [.c coords $i] [.c gettags $i] [.c itemcget $i -state]}]}
        \\set was [state]
        \\proc fails {cmd} {
        \\    set e [catch {.c {*}$cmd} m]
        \\    .c history mark bad
        \\    set n [lindex [.c history steps] 1]
        \\    .c history undo; .c history redo
        \\    list $e $n [expr {[state] eq $::was}] $m
        \\}
    );
    // The error is the one with no history, and the undo of `make` is the
    // only step.
    try expectAll(&h, &.{
        .{ "fails {itemconfigure 1 -nosuch x}", "1 1 1 {unknown option \"-nosuch\"}" },
        .{ "lrange [fails {itemconfigure 1 -width bad}] 0 2", "1 1 1" },
        .{ "lrange [fails {coords 1 a b c d}] 0 2", "1 1 1" },
        .{ "lrange [fails {move 1 x y}] 0 2", "1 1 1" },
        .{ "lrange [fails {scale all 0 0 x y}] 0 2", "1 1 1" },
        .{ "lrange [fails {raise 1 nosuch}] 0 2", "1 1 1" },
        .{ "lrange [fails {raise g nosuch}] 0 2", "1 1 1" },
        .{ "fails {itemconfigure g -fill red}", "1 1 1 {unknown option \"-fill\"}" },
        .{ "lrange [fails {group add g g}] 0 2", "1 1 1" },
        .{ "lrange [fails {group add g a -above b}] 0 2", "1 1 1" },
        .{ "lrange [fails {layer set in nosuch}] 0 2", "1 1 1" },
        .{ "lrange [fails {transform all translate 1 1}] 0 2", "1 1 1" },
        .{ "lrange [fails {bulk configure {1 99} -width {1 2}}] 0 2", "1 1 1" },
        // errorInfo and errorCode are the ones of the command.
        .{ "catch {.c itemconfigure 1 -nosuch x}; list $::errorCode [string match {unknown option*} $::errorInfo]", "{TK LOOKUP OPTION -nosuch} 1" },
        // A failure keeps the steps to redo.
        .{ ".c history undo; catch {.c itemconfigure nosuch -fill}; .c history redo; expr {[state] eq $was}", "1" },
        // A failure in a step with changes of the item keeps them.
        .{ ".c move 1 5 5; catch {.c itemconfigure 1 -nosuch x}; .c history mark m; .c history undo; set x [.c coords 1]; .c history redo; list $x [.c coords 1]", "{0.0 0.0 10.0 10.0} {5.0 5.0 15.0 15.0}" },
        // An error after a change of some items keeps what changed.
        .{ "catch {.c itemconfigure {a||g} -state hidden -width 3}; set now [list [.c itemcget a -state] [.c itemcget a -width] [.c itemcget g -state]]; .c history mark part; .c history undo; .c history redo; expr {$now eq [list [.c itemcget a -state] [.c itemcget a -width] [.c itemcget g -state]] && [llength [.c find all]] == 4}", "1" },
    });
}

test "canvas: undo gives the order of many items back with no group (ztk#2481)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\proc mk {} {.c history off; .c delete all; .c history on; foreach t {a b c d} {.c create line 0 0 1 1 -tags [list $t [expr {$t eq "d" ? "n" : "m"}]]}; .c history mark}
        \\proc o {} {lmap i [.c find all] {lindex [.c gettags $i] 0}}
        \\proc go args {mk; foreach c $args {.c {*}$c}; .c history mark; set out [list [o]]; .c history undo; lappend out [o]; .c history redo; lappend out [o] [llength [.c history get 1]]}
    );
    try expectAll(&h, &.{
        .{ "go {raise m}", "{d a b c} {a b c d} {d a b c} 1" },
        .{ "go {lower {d||c}}", "{c d a b} {a b c d} {c d a b} 1" },
        .{ "go {delete m}", "d {a b c d} d 3" },
        .{ "go {delete all}", "{} {a b c d} {} 4" },
        .{ "go {delete c b d}", "a {a b c d} a 3" },
        .{ "go {delete b a} {raise c} {delete d c}", "{} {a b c d} {} 4" },
        .{ "go {raise a} {raise b} {delete a} {lower d}", "{d c b} {a b c d} {d c b} 3" },
        // One record for the changes of one item.
        .{ "go {raise a} {move a 1 0} {raise a} {move a 1 0}", "{b c d a} {a b c d} {b c d a} 2" },
        .{ "mk; for {set k 0} {$k < 50} {incr k} {.c raise a; .c move a 1 0}; .c history mark; list [llength [.c history get 1]] [.c coords a] [.c history undo] [.c coords a] [o]", "2 {50.0 0.0 51.0 1.0} 1 {0.0 0.0 1.0 1.0} {a b c d}" },
        .{ "mk; for {set k 0} {$k < 50} {incr k} {.c raise m; .c move m 1 0}; .c history mark; list [llength [.c history get 1]] [.c history undo] [o]", "4 1 {a b c d}" },
        // A move of another item between two raises adds no record.
        .{ "mk; for {set k 0} {$k < 50} {incr k} {.c raise a; .c move b 1 0}; .c history mark; llength [.c history get 1]", "3" },
        // The handles of an editor are no record, and an undo keeps the
        // items in order.
        .{ "go {move a 1 1} {itemconfigure a -width 3} {raise a}", "{b c d a} {a b c d} {b c d a} 3" },
    });
    // Random commands on many items, with more than one in a step.
    const got = h.eval(
        \\expr {srand(2481)}
        \\proc r {n} {expr {int(rand() * $n)}}
        \\.c history off; .c delete all; .c history on
        \\foreach t {p q r s} {foreach u {1 2 3 4 5 6} {.c create line 0 0 1 1 -tags [list $t x$u]}}
        \\.c history mark
        \\proc st {} {lmap i [.c find all] {list $i [.c coords $i]}}
        \\set states [list [st]]
        \\for {set k 0} {$k < 60} {incr k} {
        \\    for {set n [expr {1 + [r 5]}]} {$n > 0} {incr n -1} {
        \\        set t [lindex {p q r s x1 x2 x3 x4 x5 x6} [r 10]]
        \\        set u [lindex {p q r s x1 x2 x3 x4 x5 x6} [r 10]]
        \\        switch [r 8] {
        \\            0 - 1 {.c raise $t}
        \\            2 {.c lower $t}
        \\            3 {if {[llength [.c find withtag $u]]} {.c raise $t $u}}
        \\            4 {if {[llength [.c find withtag $u]]} {.c lower $t $u}}
        \\            5 {.c move $t 1 1}
        \\            6 {.c delete [lindex [.c find withtag $t] 0]}
        \\            7 {.c create line 0 0 1 1 -tags [list $t $u]}
        \\        }
        \\    }
        \\    set c [.c history steps]
        \\    .c history mark $k
        \\    if {[.c history steps] ne $c} {lappend states [st]}
        \\}
        \\set last [expr {[llength $states] - 1}]
        \\for {set round 0} {$round < 2} {incr round} {
        \\    for {set k $last} {$k > 0} {incr k -1} {
        \\        .c history undo
        \\        if {[st] ne [lindex $states $k-1]} {error "undo of step $k:\n[st]\nand it was\n[lindex $states $k-1]"}
        \\    }
        \\    for {set k 1} {$k <= $last} {incr k} {
        \\        .c history redo
        \\        if {[st] ne [lindex $states $k]} {error "redo of step $k:\n[st]\nand it was\n[lindex $states $k]"}
        \\    }
        \\}
        \\expr {$last > 40}
    ) catch |e| {
        std.debug.print("{s}\n", .{h.it.str(h.it.result) catch "?"});
        return e;
    };
    try t.expectEqualStrings("1", got);
}

test "canvas: a limit at each place of a command keeps the history exact (ztk#2481)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // `sweep LIMIT PRE CMD` runs CMD with a growing compute or memory limit
    // until it passes. After each run, an undo gives the state before PRE,
    // and a redo the state after CMD. It gives two flags: a limit stopped
    // CMD, and a limit stopped it after it changed items.
    _ = try h.eval(
        \\canvas .c
        \\proc mk {} {
        \\    .c history off
        \\    .c delete all
        \\    foreach t {a b c} {.c create line 0 0 1 1 -tags $t}
        \\    .c create group -tags g
        \\    .c history on
        \\}
        \\proc st {} {lmap i [.c find all] {list $i [.c group parent $i] [.c coords $i] [.c gettags $i] [expr {[.c type $i] eq "group" ? "" : [.c itemcget $i -width]}]}}
        \\proc sweep {limit pre cmd} {
        \\    set failed 0
        \\    set changed 0
        \\    set n 0
        \\    while 1 {
        \\        mk
        \\        set old [st]
        \\        foreach c $pre {.c {*}$c}
        \\        set mid [st]
        \\        set run [subst $cmd]
        \\        set e [catch {ztk::limit $limit $n {.c {*}$run}}]
        \\        set now [st]
        \\        if {$e} {set failed 1; if {$now ne $mid} {set changed 1}}
        \\        .c history mark
        \\        .c history undo
        \\        if {[st] ne $old} {error "undo of \"$cmd\" with $limit $n: [st]\nand it was $old"}
        \\        .c history redo
        \\        if {[st] ne $now} {error "redo of \"$cmd\" with $limit $n: [st]\nand it was $now"}
        \\        if {!$e} break
        \\        if {$n > 100000000} {error "\"$cmd\" does not pass"}
        \\        set n [expr {$limit eq "-compute" ? $n + 1 : $n + 1 + $n / 8}]
        \\    }
        \\    list $failed $changed
        \\}
        \\set cmds {
        \\    {} {raise a||b||c}
        \\    {} {lower a||c}
        \\    {} {move a||b||c 5 5}
        \\    {} {delete a||b}
        \\    {} {group add g a||b}
        \\    {} {create line 0 0 5 5 -tags z}
        \\    {} {bulk create line {0 0 5 5 1 1 6 6 2 2 7 7}}
        \\    {} {bulk configure {[.c find withtag a||b||c]} -width {2 3 4}}
        \\    {{lower a||b}} {raise a||b}
        \\    {{raise a} {move a 1 1}} {raise a||b||c}
        \\    {{itemconfigure a -width 3} {lower b}} {raise a||c}
        \\    {{move a 1 1} {raise a}} {delete a||b}
        \\    {{group add g a}} {group add g a||b}
        \\    {{create line 1 1 2 2 -tags y} {raise a y}} {raise y||b}
        \\}
    );
    try expectAll(&h, &.{
        .{ "foreach {pre cmd} $cmds {if {[lindex [sweep -compute $pre $cmd] 0] != 1} {error \"$pre, $cmd\"}}", "" },
        .{ "foreach {pre cmd} $cmds {sweep -memory $pre $cmd}", "" },
        // A command that a limit stops keeps the steps to redo.
        .{ "mk; .c raise a; .c history mark; .c history undo; set e [catch {ztk::limit -compute 2 {.c raise b||c}}]; list $e [.c history redo] [.c gettags [lindex [.c find all] end]]", "1 1 a" },
    });
}

test "canvas: a step has one record for each item that it touched (ztk#2481)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\for {set i 0} {$i < 100} {incr i} {.c create line 0 0 1 1 -tags t[expr {$i % 2}]}
        \\.c history on
        \\set was [.c find all]
        \\proc turn {n} {for {set k 0} {$k < $n} {incr k} {.c raise t0; .c raise t1}; .c history mark}
    );
    // The records and the work are the ones of one turn. The first item
    // keeps its place.
    for ([_][]const u8{ "turn 1", "turn 350" }) |script| {
        _ = try h.eval(script);
        try expectAll(&h, &.{.{ "llength [.c history get 0]", "99" }});
        try expectWork(&h, 3_000, ".c history undo; expr {[.c find all] eq $was}", "1");
        try expectWork(&h, 3_000, ".c history redo; list [lindex [.c find all] 0] [lindex [.c find all] 49] [lindex [.c find all] 50] [lindex [.c find all] end]", "1 99 2 100");
        _ = try h.eval(".c history undo; .c history clear");
    }
    // The same in a group, with other items.
    _ = try h.eval(".c create group -tags g; .c group add g t0||t1; for {set i 0} {$i < 50} {incr i} {.c create line 0 0 1 1}; .c history clear; set was [.c find all]; turn 350");
    try expectWork(&h, 4_000, ".c history undo; expr {[.c find all] eq $was}", "1");
}

test "canvas: dchars leaves a line with one point, and a failed command records what it changed (ztk#2481)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "canvas .c; .c create line 0 0 10 10; .c history on; .c dchars 1 0 1; .c history mark; .c history undo; set x [.c coords 1]; .c history redo; list $x [.c coords 1]", "{0.0 0.0 10.0 10.0} {10.0 10.0}" },
        .{ ".c delete 1; .c history mark; .c history undo; set x [.c coords 1]; .c history undo; list $x [.c coords 1]", "{10.0 10.0} {0.0 0.0 10.0 10.0}" },
        .{ ".c create line 0 0 5 5; .c create group; .c create line 0 0 6 6; .c history clear; catch {.c itemconfigure all -fill red}; .c history mark; .c history get 0", "{config 1 -fill #000000 red} {config 2 -fill #000000 red}" },
    });
}

test "canvas: the history with changes that it does not record" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The handles of a selection are above the items, and the tool makes
    // them again after an undo.
    _ = try h.eval(
        \\canvas .c -closeenough 0; pack .c
        \\foreach x {10 60 110} {.c create rectangle $x 10 [expr {$x + 30}] 40 -fill red}
        \\.c history on
        \\ztk::canvas select .c
        \\proc o {} {lmap i [.c find all] {if {"ztk::handle" in [.c gettags $i]} continue; set i}}
        \\update
        \\ztk::canvas event .c press 20 20 0; ztk::canvas event .c release 20 20 0
    );
    try expectAll(&h, &.{
        .{ "expr {[llength [.c find withtag ztk::handle]] > 0}", "1" },
        .{ ".c raise 1; .c history mark; list [o] [.c history undo] [o] [.c history redo] [o]", "{2 3 1} 1 {1 2 3} 1 {2 3 1}" },
        .{ "lrange [lindex [.c history get 0] 0] 0 2", "order 1 0" },
    });
    // The item below is gone: the item still goes to its layer.
    try expectAll(&h, &.{
        .{ "ztk::canvas select .c off; destroy .c; canvas .c; .c layer create over; .c layer current default; foreach t {a b x} {.c create line 0 0 1 1 -tags $t}; .c layer set x over; .c history on; .c raise x; .c history mark; .c history quiet {.c layer set x default; .c delete b}; .c history undo; .c layer of x", "over" },
        // The layer comes back with its own step, before the item.
        .{ "destroy .c; canvas .c; .c create line 0 0 1 1 -tags a; .c layer create old; .c create line 0 0 1 1 -tags z; .c history on; .c delete z; .c history mark; .c layer delete old; .c layer create new; .c history undo; .c history undo; list [.c layer of z] [.c find all] [.c layer names]", "old {1 2} {default old}" },
    });
    // A group that a quiet change made too deep: the item stays, and the
    // canvas keeps its limit of levels.
    try expectAll(&h, &.{.{
        \\destroy .c; canvas .c
        \\proc chain {n tag} {set p {}; for {set i 0} {$i < $n} {incr i} {set p [.c create group -parent $p -tags $tag$i]}; return $p}
        \\.c create group -tags p
        \\chain 600 c
        \\set q [chain 500 q]
        \\.c group add p c0
        \\.c history on
        \\.c group remove c0
        \\.c history mark
        \\.c history quiet {.c group add $q p}
        \\.c history undo
        \\set out [list [.c group parent c0]]
        \\.c history redo
        \\lappend out [.c group parent c0] [llength [.c find all]]
        ,
        "{} {} 1101",
    }});
}

test "canvas groups: layer set out of a group is a change and a record" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create group -tags g; foreach t {a b c} {.c create line 0 0 1 1 -tags $t -parent g}; .c layer create over; .c create line 0 0 1 1 -tags z; .c history on; .c changes on");
    try expectAll(&h, &.{
        .{ ".c layer set b over; .c history mark; list [.c changes get] [.c find all] [.c layer of b] [.c history get 0]", "{{3 layer} {3 group}} {1 2 4 5 3} over {{layer 3 default over} {group 3 1 0} {order 3 2 5}}" },
        .{ ".c history undo; list [.c find all] [.c layer of b] [.c group children g]", "{1 2 3 4 5} default {2 3 4}" },
        .{ ".c history redo; list [.c find all] [.c layer of b] [.c group children g]", "{1 2 4 5 3} over {2 4}" },
        .{ ".c changes get; .c history clear; .c layer set z default; .c history mark; list [.c changes get] [.c history get 0]", "{{5 layer}} {{layer 5 over default}}" },
    });
}

test "canvas groups: random commands with layers undo and redo the order, the groups, and the layers" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const got = h.eval(
        \\canvas .c
        \\expr {srand(1249)}
        \\proc r {n} {expr {int(rand() * $n)}}
        \\foreach l {one two} {.c layer create $l}
        \\set names [.c layer names]
        \\proc st {} {lmap i [.c find all] {list $i [.c group parent $i] [.c layer of $i]}}
        \\# The layers go up, and each item is in the group of the item below
        \\# it, or is in that item, or goes up from it to a group above.
        \\proc sound {} {
        \\    set rank -1
        \\    set above {}
        \\    foreach e [st] {
        \\        lassign $e i p l
        \\        set n [lsearch -exact $::names $l]
        \\        if {$n < $rank} {error "item $i of the layer $l is above a higher layer: [st]"}
        \\        set rank $n
        \\        while {[llength $above] && [lindex $above end 0] ne $p} {set above [lrange $above 0 end-1]}
        \\        if {$p ne "" && ![llength $above]} {error "item $i is not in the run of its group $p: [st]"}
        \\        if {$p ne "" && [lindex $above end 1] ne $l} {error "item $i is not in the layer of its group $p: [st]"}
        \\        lappend above [list $i $l]
        \\    }
        \\}
        \\proc any {} {set l [.c find all]; lindex $l [r [llength $l]]}
        \\proc grp {} {set l [lmap i [.c find all] {if {[.c type $i] ne "group"} continue; set i}]; lindex $l [r [llength $l]]}
        \\proc go {} {
        \\    set x [any]; set g [grp]
        \\    switch [r 12] {
        \\        0 {.c create group}
        \\        1 {if {$g ne ""} {.c create group -parent $g}}
        \\        2 {.c create line 0 0 1 1 -tags t[r 5]}
        \\        3 {if {$g ne ""} {.c create line 0 0 1 1 -parent $g -tags t[r 5]}}
        \\        4 {if {$g ne ""} {catch {.c group add $g t[r 5]}}}
        \\        5 {if {$g ne ""} {catch {.c group add $g $x}}}
        \\        6 {if {$x ne ""} {.c group remove $x}}
        \\        7 {if {$g ne "" && [r 3] == 0} {.c group ungroup $g}}
        \\        8 {if {$x ne ""} {.c [lindex {raise lower} [r 2]] t[r 5] $x}}
        \\        9 {if {$x ne ""} {.c [lindex {raise lower} [r 2]] $x}}
        \\        10 {if {$x ne "" && [r 4] == 0} {.c delete $x}}
        \\        11 {.c layer current [lindex $::names [r 3]]; if {$x ne "" && [.c group parent $x] ne ""} {.c layer set $x [lindex $::names [r 3]]}}
        \\    }
        \\}
        \\for {set k 0} {$k < 200} {incr k} {go; sound}
        \\.c history on
        \\set states [list [st]]
        \\for {set k 0} {$k < 150} {incr k} {
        \\    for {set n [expr {1 + [r 4]}]} {$n > 0} {incr n -1} {go}
        \\    set c [.c history steps]
        \\    .c history mark $k
        \\    if {[.c history steps] ne $c} {lappend states [st]}
        \\}
        \\set last [expr {[llength $states] - 1}]
        \\for {set k $last} {$k > 0} {incr k -1} {
        \\    .c history undo; sound
        \\    if {[st] ne [lindex $states $k-1]} {error "undo of step $k: [.c history get [expr {$k - 1}]]\n[st]\nand it was\n[lindex $states $k-1]"}
        \\}
        \\for {set k 1} {$k <= $last} {incr k} {
        \\    .c history redo; sound
        \\    if {[st] ne [lindex $states $k]} {error "redo of step $k: [.c history get [expr {$k - 1}]]\n[st]\nand it was\n[lindex $states $k]"}
        \\}
        \\expr {$last > 80}
    ) catch |e| {
        std.debug.print("{s}\n", .{h.it.str(h.it.result) catch "?"});
        return e;
    };
    try t.expectEqualStrings("1", got);
}

test "canvas groups: transform reads, the exports, and the item state of a deleted group" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c; .c create rectangle 5 5 50 50 -fill red -tags a; .c create text 60 60 -text word -tags b; update; set svg [.c svg]; proc ps {} {regsub -line {^%%CreationDate.*$} [.c postscript] {}}; set ps [ps]; set pdf [string length [.c pdf]]; .c create group -tags g; .c group add g {a||b}; update");
    try expectAll(&h, &.{
        .{ "list [.c transform all] [.c transform all canvas] [.c transform all map 1 2] [.c transform g unmap 1 2]", "{1 0 0 1 0 0} {1 0 0 1 0 0} {1.0 2.0} {1.0 2.0}" },
        .{ "lmap op {{translate 1 1} {rotate 5} {scale 2} {skew 1 1} {{1 0 0 1 5 5}}} {catch {.c transform all {*}$op} m; set m}", "{item 3 is a group: a group has no transform} {item 3 is a group: a group has no transform} {item 3 is a group: a group has no transform} {item 3 is a group: a group has no transform} {item 3 is a group: a group has no transform}" },
        .{ "list [.c coords a] [.c transform a]", "{5.0 5.0 50.0 50.0} {1 0 0 1 0 0}" },
        .{ "list [string equal $svg [.c svg]] [string equal $ps [ps]] [expr {$pdf == [string length [.c pdf]]}]", "1 1 1" },
        // The focus and the binding of an item stay with ungroup and go
        // with a delete of its group.
        .{ ".c focus b; .c bind 2 <Button-1> {set hit 1}; .c group ungroup g; list [.c focus] [.c bind 2 <Button-1>]", "2 {set hit 1}" },
        .{ ".c create group -tags g; .c group add g b; .c bind 4 <Button-1> x; .c delete g; list [.c focus] [catch {.c bind 2 <Button-1>}] [catch {.c bind 4 <Button-1>}] [.c find all]", "{} 1 1 1" },
    });
    // The item under the pointer.
    _ = try h.eval(".c create group -tags g; .c group add g a; update");
    const c = h.app.find(".c").?;
    const d = @import("../canvas/canvas.zig").dataOf(c);
    d.current = d.store.get(1);
    try expectAll(&h, &.{
        .{ ".c group ungroup g; .c find withtag current", "1" },
        .{ ".c create group -tags g; .c group add g a; .c delete g; list [.c find withtag current] [.c find all]", "{} {}" },
        .{ "update; .c find all", "" },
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

test "canvas groups: the group gives its members the layer, also in the undo" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\proc st {} {lmap i [.c find all] {list [lindex [.c gettags $i] 0] [.c layer of $i] [.c group parent $i]}}
        \\proc turn {script} {
        \\    set was [st]
        \\    uplevel #0 $script
        \\    .c history mark
        \\    set now [st]
        \\    .c history undo
        \\    set back [st]
        \\    .c history redo
        \\    list $now [expr {$back eq $was}] [expr {[st] eq $now}]
        \\}
        \\.c layer create over
        \\.c layer current default
        \\.c create group -tags g
        \\.c create line 0 0 1 1 -tags a -parent g
        \\.c create line 0 0 1 1 -tags z
        \\.c layer set z over
        \\.c create line 0 0 2 2 -tags b
        \\.c history on
    );
    try expectAll(&h, &.{
        // The group and the member that comes in from another layer.
        .{ "turn {.c group add g z}", "{{g default {}} {a default 1} {z default 1} {b default {}}} 1 1" },
        // The layer of the group goes to all its members.
        .{ "turn {.c layer set g over}", "{{b default {}} {g over {}} {a over 1} {z over 1}} 1 1" },
        // The last layer of a member wins only when it leaves the group.
        .{ "turn {.c layer set a default}", "{{b default {}} {a default {}} {g over {}} {z over 1}} 1 1" },
        // A layer that goes away, with a group in it.
        .{ "turn {.c group add g a; .c layer delete over -into default}", "{{b default {}} {g default {}} {z default 1} {a default 1}} 1 1" },
        .{ "turn {.c layer create top; .c layer set g top; .c layer move top below default}", "{{g top {}} {z top 1} {a top 1} {b default {}}} 1 1" },
        .{ "turn {.c layer delete top}", "{{b default {}}} 1 1" },
        .{ ".c history undo; .c history undo; st", "{b default {}} {g default {}} {z default 1} {a default 1}" },
    });
}

test "canvas groups: a group, a layer, and a path in one step" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\proc st {} {lmap i [.c find all] {list $i [.c type $i] [.c layer of $i] [.c group parent $i] [.c coords $i]}}
        \\.c layer create over
        \\.c layer current default
        \\.c create path {M 0 0 L 9 0 L 9 9 Z} -tags p
        \\.c create line 0 0 3 3 -tags l
        \\.c create group -tags g
        \\.c create oval 1 1 5 5 -tags o -parent g
        \\.c history on
        \\set was [st]
        \\.c group add g p
        \\.c layer set g over
        \\.c path reverse p
        \\.c move p 10 10
        \\.c create path {M 1 1 L 2 2} -parent g
        \\.c raise p
        \\.c layer create low -below default
        \\.c layer set l low
        \\.c history mark
        \\set now [st]
    );
    try expectAll(&h, &.{
        .{ "lmap e $now {lrange $e 0 3}", "{2 line low {}} {3 group over {}} {4 oval over 3} {5 path over 3} {1 path over 3}" },
        .{ "llength [lindex [.c history steps] 0]", "1" },
        .{ ".c history undo; expr {[st] eq $was}", "1" },
        .{ "list [.c layer names] [.c type 5]", "{default over} {}" },
        .{ ".c history redo; expr {[st] eq $now}", "1" },
        .{ ".c history undo; expr {[st] eq $was}", "1" },
    });
}

test "canvas groups: three levels, raised, deleted, and brought back" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\proc st {} {lmap i [.c find all] {list $i [.c group parent $i]}}
        \\.c create group -tags one
        \\.c create line 0 0 1 1 -parent one
        \\.c create group -tags two -parent one
        \\.c create line 0 0 1 1 -parent two
        \\.c create group -tags three -parent two
        \\.c create line 0 0 1 1 -parent three -tags deep
        \\.c create line 0 0 1 1 -parent three
        \\.c create line 0 0 1 1 -parent one
        \\.c create line 0 0 1 1 -tags top
        \\.c history on
        \\set a [st]
        \\.c raise one; .c raise two; .c raise deep; .c history mark raise
        \\set b [st]
        \\.c delete three; .c history mark three
        \\set c [st]
        \\.c delete one; .c history mark one
    );
    try expectAll(&h, &.{
        .{ "set a", "{1 {}} {2 1} {3 1} {4 3} {5 3} {6 5} {7 5} {8 1} {9 {}}" },
        .{ "set b", "{9 {}} {1 {}} {2 1} {8 1} {3 1} {4 3} {5 3} {7 5} {6 5}" },
        .{ "set c", "{9 {}} {1 {}} {2 1} {8 1} {3 1} {4 3}" },
        .{ "st", "{9 {}}" },
        .{ ".c history undo; expr {[st] eq $c}", "1" },
        .{ ".c history undo; list [expr {[st] eq $b}] [.c gettags 5] [.c group descendants one]", "1 three {2 8 3 4 5 7 6}" },
        .{ ".c history undo; expr {[st] eq $a}", "1" },
        .{ ".c history redo; expr {[st] eq $b}", "1" },
        .{ ".c history redo; .c history redo; st", "{9 {}}" },
        .{ ".c history undo; .c history undo; .c history undo; expr {[st] eq $a}", "1" },
    });
}

test "canvas groups: a redo ends with a circle of groups and a chain that is too deep" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The two quiet changes put A in B, which goes into A in the redo, and
    // make the place of E too deep.
    _ = try h.eval(
        \\canvas .c
        \\set B [.c create group]; set A [.c create group]
        \\proc chain {g n} {for {set i 0} {$i < $n} {incr i} {set g [.c create group -parent $g]}; return $g}
        \\set last [chain $A 600]
        \\set E [.c create group]; set D [.c create group]; chain $D 600
        \\.c history on
        \\.c group add $A $B
        \\.c group add $E $D
        \\.c history mark s
        \\.c history undo
        \\.c history quiet {.c group add $B $A; .c group add $last $E}
        \\.c history redo
        \\proc st {} {list [llength [lsort -unique [.c find all]]] [llength [.c find all]] [expr {[.c group parent $::A] eq $::B}] [.c group parent $::B]}
    );
    try expectAll(&h, &.{
        .{ "st", "1204 1204 1 {}" },
        .{ ".c history undo; st", "1204 1204 1 {}" },
    });
}
