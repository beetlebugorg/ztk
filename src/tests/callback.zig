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

test "callback: dump goes on with the tags that its -command leaves" {
    try expectScript(false,
        \\text .t
        \\.t insert end "aaaa bbbb cccc dddd\n"
        \\.t tag add firsttagname 1.2 1.8
        \\.t tag add secondtagname 1.4 1.9
        \\set log {}
        \\proc cb {k v i} {lappend ::log $k $v $i; .t tag delete firsttagname secondtagname}
        \\.t dump -tag -command cb 1.0 end
        \\set log
    , "tagon firsttagname 1.2");
}

test "callback: dump goes on with the text that its -command leaves" {
    try expectScript(false,
        \\text .t
        \\.t insert end "aaaa bbbb\nline2\n"
        \\.t mark unset current
        \\.t tag add A 1.2 1.4
        \\set log {}
        \\proc cb {k v i} {lappend ::log $k $v $i; if {[llength $::log] == 3} {.t insert 1.3 QQ}}
        \\.t dump -text -tag -command cb 1.0 end
        \\set log
    , "text aa 1.0 tagon A 1.2 text aQQa 1.2 tagoff A 1.6 text { bbbb\n} 1.6 text {line2\n} 2.0 text {\n} 3.0");
}

test "callback: a dump ends when its -command destroys the text" {
    try expectScript(false,
        \\text .t
        \\.t insert end "abc\ndef\n"
        \\set log {}
        \\proc cb {k v i} {lappend ::log $k; destroy .t}
        \\list [catch {.t dump -text -command cb 1.0 end}] $log [winfo exists .t]
    , "0 text 0");
}

// wish 9.1.0 ends with a segmentation fault here.
test "callback: an undo whose wrapped command destroys the text leaves its peer" {
    try expectScript(false,
        \\text .b -undo 1
        \\.b peer create .a
        \\.a insert end "one\ntwo\nthree\n"
        \\.a edit separator
        \\rename .a _a
        \\proc .a args {
        \\    if {[lindex $args 0] in {insert delete}} {destroy .a; return}
        \\    _a {*}$args
        \\}
        \\.a edit undo
        \\proc deep n {
        \\    if {!$n} return
        \\    deep [expr {$n - 1}]
        \\    .b insert 1.0 "x\ny\n"
        \\    .b delete 1.0 2.0
        \\}
        \\deep 10
        \\list [winfo exists .b] [.b count -lines 1.0 end]
    , "1 14");
}

test "callback: an undo whose wrapped command makes a peer keeps the views" {
    try expectScript(false,
        \\text .a -undo 1
        \\.a insert end "one\ntwo\nthree\n"
        \\.a edit separator
        \\rename .a _a
        \\proc .a args {
        \\    if {[lindex $args 0] in {insert delete} && ![winfo exists .b]} {_a peer create .b}
        \\    uplevel 1 _a $args
        \\}
        \\.a edit undo
        \\.b insert 1.0 "x\ny\n"
        \\set r [list [.b get 1.0 end]]
        \\.a insert 1.0 "x\ny\n"
        \\.b configure -startline 2 -endline 3
        \\lappend r [.b get 1.0 end]
        \\.a delete 1.0 end
        \\destroy .b
        \\.a insert 1.0 "x\ny\n"
        \\.a delete 1.0 3.0
        \\update
        \\lappend r [.a get 1.0 end]
    , "{x\ny\n\n} {y\n} {\n}");
}

test "callback: an undo whose wrapped command fails leaves no parked view" {
    try expectScript(false,
        \\text .b -undo 1
        \\.b peer create .a
        \\.a insert end "one\ntwo\nthree\n"
        \\.a edit separator
        \\rename .a _a
        \\proc .a args {
        \\    if {[lindex $args 0] in {insert delete}} {_a peer create .c; error stop}
        \\    uplevel 1 _a $args
        \\}
        \\catch {.a edit undo}
        \\.b insert 1.0 "x\ny\n"
        \\.c delete 1.0 3.0
        \\.b get 1.0 end
    , "one\ntwo\nthree\n\n");
}

test "callback: wm forget in the Map binding of the frame ends the frame" {
    try expectScript(false,
        \\frame .f -width 80 -height 60
        \\wm manage .f
        \\bind .f <Map> {bind .f <Map> {}; wm forget .f}
        \\update
        \\list [winfo exists .f] [winfo toplevel .f]
    , "1 .");
}

test "callback: event generate -warp ends when the binding destroys the widget" {
    try expectScript(false,
        \\toplevel .t -width 100 -height 100
        \\button .t.b
        \\pack .t.b
        \\update
        \\bind .t.b <Motion> {destroy .t}
        \\event generate .t.b <Motion> -warp 1 -x 5 -y 5
        \\update
        \\winfo exists .t
    , "0");
}

// `wish` 9.1.0 also sends <Enter> of the deleted item B, so its log is
// `leaveA enterB`. ztk sends no event for an item that is gone.
test "callback: a tag Leave binding that deletes the next item of a treeview" {
    try expectScript(true,
        \\ttk::treeview .t -height 5
        \\pack .t
        \\.t insert {} end -id A -text itemA -tags ta
        \\.t insert {} end -id B -text itemB -tags tb
        \\set log {}
        \\.t tag bind ta <Leave> {lappend log leaveA; %W delete B}
        \\.t tag bind tb <Enter> {lappend log enterB}
        \\update
        \\lassign [.t bbox A] x y w h
        \\incr x 5
        \\incr y 5
        \\event generate .t <Motion> -x $x -y $y
        \\event generate .t <Motion> -x $x -y [expr {$y + $h}]
        \\update
        \\event generate .t <Motion> -x $x -y $y
        \\list $log [.t children {}]
    , "leaveA A");
}

test "callback: a treeview sort whose -command deletes items" {
    try expectScript(true,
        \\ttk::treeview .t -columns c
        \\foreach p {p1 p2 p3} {
        \\    .t insert {} end -id $p -values $p
        \\    foreach i {x3 x1 x2} {.t insert $p end -id $p$i -values $i}
        \\}
        \\proc cmp {a b} {
        \\    if {[string match x* $a] && [.t exists p2]} {.t delete {p2 p3}; set ::z [string repeat Q 200]}
        \\    string compare $a $b
        \\}
        \\list [catch {.t sort {} -column c -recurse -command cmp}] [.t children {}] [.t children p1]
    , "0 p1 {p1x1 p1x2 p1x3}");
}

// wish 9.1.0 shows the deleted item and ends with a segmentation fault.
test "callback: a treeview sort whose -command deletes an empty item" {
    try expectScript(true,
        \\ttk::treeview .t -columns c
        \\.t insert {} end -id holder -values h
        \\.t insert holder end -id other -values other
        \\.t insert {} end -id e1 -text emptyitem -values {{}}
        \\foreach i {x3 x1 x2} {.t insert {} end -id $i -values $i}
        \\proc cmp {a b} {
        \\    if {[.t exists e1]} {.t delete e1; .t move other {} end; set ::z [string repeat Q 300]}
        \\    string compare $a $b
        \\}
        \\list [catch {.t sort {} -column c -ignoreempty -command cmp}] [.t children {}]
    , "0 {holder x1 x2 x3 other}");
}

// wish 8.6.16 ends with a segmentation fault here.
test "callback: an Unmap binding that deletes the embed of the window" {
    try expectScript(false,
        \\text .t
        \\pack .t
        \\frame .t.f -width 20 -height 20
        \\frame .t.g -width 20 -height 20
        \\.t window create 1.0 -window .t.f -create {set ::c 1}
        \\update
        \\set r [winfo ismapped .t.f]
        \\bind .t.f <Unmap> {lappend r unmap; .t delete 1.0 end}
        \\lappend r [catch {.t window configure 1.0 -window .t.g -create {set ::c 2}}] [.t window names]
    , "1 unmap 0 {}");
}

// wish 8.6.16 ends with a segmentation fault here.
test "callback: a Destroy binding of an embedded window that deletes the text" {
    try expectScript(false,
        \\text .t
        \\pack .t
        \\.t insert end "aaaa\nbbbb\ncccc\ndddd\n"
        \\frame .f -width 9 -height 9
        \\.t window create 3.1 -window .f
        \\update
        \\bind .f <Destroy> {.t delete 1.0 end}
        \\.t delete 1.0 1.2 2.1 4.2
        \\.t get 1.0 end
    , "\n");
}

test "callback: a Destroy binding of an embedded window that inserts text" {
    try expectScript(false,
        \\text .t
        \\pack .t
        \\.t insert end "aaaa\nbbbb\ncccc\ndddd\n"
        \\frame .f -width 9 -height 9
        \\.t window create 3.1 -window .f
        \\update
        \\bind .f <Destroy> {.t insert 1.0 "Q\nR\n"}
        \\.t delete 2.1 4.2
        \\.t get 1.0 end
    , "Q\nR\naaaa\nbdd\n\n");
}

test "callback: a second document that wm makes stays when the first one fails" {
    try expectScript(false,
        \\rename wm _wm
        \\set in 0
        \\proc wm args {
        \\    if {[lindex $args 0] eq "protocol" && !$::in} {
        \\        set ::in 1
        \\        ztk::document create doctwo
        \\        error stop
        \\    }
        \\    uplevel 1 _wm $args
        \\}
        \\text .t -undo 1
        \\set r [list [catch {ztk::document create docone -history .t -window .} m] $m]
        \\for {set i 0} {$i < 40} {incr i} {set v$i [string repeat Q [expr {$i * 12}]]}
        \\.t insert end hello
        \\update
        \\doctwo configure -history .t
        \\.t insert end hello
        \\update
        \\lappend r [info commands doc*] [doctwo modified]
    , "1 stop doctwo 1");
}

test "callback: a write trace that changes -listvariable during configure" {
    try expectScript(false,
        \\listbox .l
        \\.l insert end a b c
        \\trace add variable listvarname1 write {.l configure -listvariable otherothername1;#}
        \\.l configure -listvariable listvarname1
        \\set otherothername1 {x y}
        \\list [.l cget -listvariable] [.l get 0 end] $listvarname1
    , "otherothername1 {x y} {a b c}");
}

test "callback: an edit ends when its -validatecommand edits the entry" {
    inline for (.{ "ttk::entry", "ttk::spinbox", "ttk::combobox" }) |cmd| {
        try expectScript(false, "set c " ++ cmd ++
            \\
            \\set r {}
            \\foreach change {
            \\    {.e delete 0 end} {.e insert 0 QQ} {set ::v zz} {set ::v abcdefghijkl} {.e insert 0 {}}
            \\} {
            \\    foreach edit {{.e insert 10 XYZ} {.e delete 5 8}} {
            \\        catch {destroy .e}
            \\        set v abcdefghijkl
            \\        $c .e -textvariable v
            \\        .e configure -validate key -validatecommand "$change; expr 1"
            \\        eval $edit
            \\        lappend r [.e get]
            \\    }
            \\}
            \\set r
        , "{} {} QQabcdefghijkl QQabcdefghijkl zz zz abcdefghijkl abcdefghijkl abcdefghijXYZkl abcdeijkl");
    }
}

test "callback: a classic entry goes on with an edit after a write of the same text" {
    inline for (.{ "entry", "spinbox" }) |cmd| {
        try expectScript(false, "set c " ++ cmd ++
            \\
            \\set r {}
            \\foreach change {{set ::v zz} {set ::v abcdefghijkl} {.e insert 0 Q} {.e insert 0 {}}} {
            \\    catch {destroy .e}
            \\    set v abcdefghijkl
            \\    $c .e -textvariable v
            \\    .e configure -validate key -validatecommand "$change; expr 1"
            \\    .e insert 10 XYZ
            \\    lappend r [.e get] [.e cget -validate]
            \\}
            \\set r
        , "abcdefghijkl none abcdefghijXYZkl key Qabcdefghijkl none abcdefghijXYZkl key");
    }
}

test "callback: a window in two managers of one kind leaves the first one" {
    try expectScript(false,
        \\ttk::notebook .a
        \\ttk::notebook .b
        \\frame .f
        \\pack .a .b
        \\.a add .f
        \\.b add .f
        \\update
        \\set r [list [.a tabs] [.b tabs]]
        \\destroy .f
        \\update
        \\foreach i {0 1 2 3} {frame .g$i}
        \\lappend r [.a tabs] [.b tabs]
    , "{} .f {} {}");
    try expectScript(false,
        \\text .a
        \\text .b
        \\frame .f -width 9 -height 9
        \\pack .a .b
        \\.a window create 1.0 -window .f
        \\.b window create 1.0 -window .f
        \\update
        \\set r [list [.a window names] [.b window names]]
        \\destroy .f
        \\update
        \\foreach i {0 1 2 3} {frame .g$i}
        \\lappend r [.a window names] [.b window names]
    , "{} .f {} {}");
    try expectScript(false,
        \\canvas .a
        \\canvas .b
        \\frame .f -width 9 -height 9
        \\pack .a .b
        \\.a create window 5 5 -window .f
        \\.b create window 5 5 -window .f
        \\update
        \\set r [list [.a itemcget 1 -window] [.b itemcget 1 -window]]
        \\destroy .f
        \\update
        \\foreach i {0 1 2 3} {frame .g$i}
        \\lappend r [.a itemcget 1 -window] [.b itemcget 1 -window]
    , "{} .f {} {}");
}

test "callback: an error of a write trace during menu add keeps the entry" {
    try expectScript(true,
        \\trace add variable c write {error boom;#}
        \\menu .m -tearoff 0
        \\list [catch {.m add checkbutton -label Check -variable c} m] $m [.m entrycget 0 -label]
    , "0 e001 Check");
}

test "callback: a write trace that deletes the entry during menu insert" {
    try expectScript(true,
        \\menu .m -tearoff 0
        \\trace add variable v write {.m delete 0 end;#}
        \\list [.m insert 0 checkbutton -label one -variable v] [.m index end]
    , "e001 {}");
}

test "callback: a menu cascade to a clone of its own menu ends" {
    try expectScript(true,
        \\menu .m -tearoff 0
        \\.m add cascade -label x -menu .m.t
        \\set r [catch {.m clone .m.t}]
        \\. configure -menu .m
        \\lappend r [winfo exists .m.t] [. cget -menu]
    , "1 1 .m");
}

test "callback: wm manage in the Unmap binding of wm manage makes one window" {
    try expectScript(false,
        \\frame .c
        \\pack .c
        \\update
        \\bind .c <Unmap> {wm manage .c}
        \\wm manage .c
        \\update
        \\set r [list [wm stackorder .]]
        \\bind .c <Unmap> {}
        \\destroy .c
        \\lappend r [wm stackorder .]
        \\update
        \\lappend r [wm stackorder .]
    , "{. .c} . .");
}

test "callback: dump -command runs at the global level" {
    try expectScript(false,
        \\text .t
        \\.t insert end abc
        \\proc cb {args} {lappend ::r [info level] [uplevel 1 {info exists loc}]}
        \\proc p {} {set loc 1; .t dump -command cb 1.0 1.1}
        \\set r {}
        \\p
        \\set r
    , "1 0");
}

test "callback: an error of dump -command is a background error" {
    try expectScript(false,
        \\proc bgerror m {lappend ::errors $m}
        \\text .t
        \\.t insert end abc\ndef
        \\set r {}
        \\set errors {}
        \\set n 0
        \\lappend r [catch {.t dump -text -command {incr n; error boom;#} 1.0 2.1}] $n
        \\update
        \\lappend r $errors
    , "0 2 {boom boom}");
}

test "callback: dump -command that destroys the text or deletes its lines" {
    try expectScript(false,
        \\image create photo i -width 4 -height 4
        \\set r {}
        \\foreach {what change} {-text {destroy .t} -window {destroy .t} -image {destroy .t} -mark {.t delete 1.0 end}} {
        \\    catch {destroy .t}
        \\    text .t
        \\    .t insert end one\ntwo\nthree
        \\    frame .t.f
        \\    .t window create 2.1 -window .t.f
        \\    .t image create 2.2 -image i
        \\    .t mark set m 3.2
        \\    set n 0
        \\    .t dump $what -command "incr n; $change;#" 2.0 end
        \\    lappend r $n
        \\}
        \\set r
    , "1 1 1 1");
}

// `wish` can crash when the trace destroys the listbox.
test "callback: a read trace that changes -listvariable or destroys the listbox" {
    try expectScript(false,
        \\set u {a b}
        \\set u2 {p q r}
        \\listbox .k
        \\trace add variable u read {
        \\    trace remove variable u read [lindex [trace info variable u] 0 1]
        \\    .k configure -listvariable u2
        \\    #}
        \\.k configure -listvariable u
        \\set r [list [.k cget -listvariable]]
        \\set u2 {1 2}
        \\lappend r [.k get 0 end]
        \\set u {9 9 9}
        \\lappend r [.k get 0 end] [llength [trace info variable u]]
        \\set v {a b c}
        \\listbox .l
        \\trace add variable v read {destroy .l;#}
        \\catch {.l configure -listvariable v}
        \\lappend r [winfo exists .l] [llength [trace info variable v]]
    , "u2 {1 2} {1 2} 0 0 1");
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

test "callback: dump -command gives the result of its last script" {
    try expectScript(false,
        \\proc bgerror m {}
        \\text .t
        \\.t insert end "abc\ndef\nghi"
        \\proc cb args {if {[incr ::n] == 2} {error x}; return R$::n}
        \\set n 0
        \\set r [list [.t dump -text -command cb 1.0 end]]
        \\set n 0
        \\lappend r [.t dump -text -command cb 1.0 2.1] [.t dump -image -command cb 1.0 end]
        \\proc cb args {destroy .t; return Z}
        \\lappend r [.t dump -text -command cb 1.0 end]
        \\update
        \\set r
    , "R4 {} {} Z");
}

// The results are the ones of wish 8.6.16 and 9.1.0.
test "callback: an Unmap binding that shows the window again gives one Map" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc log {w} { bind $w <Unmap> {lappend log U%W}; bind $w <Map> {lappend log M%W} }
        \\proc run {script} { set ::log {}; eval $script; update; update; return $::log }
        \\toplevel .t; frame .h; button .h.b -text x; pack .h .h.b; update; update
        \\log .t; bind .t <Unmap> {lappend log U%W; wm deiconify .t; update}
        \\log .h.b; log .h; bind .h <Unmap> {lappend log U%W; pack .h; update}
    );
    try t.expectEqualStrings("U.t M.t", try h.eval("run {wm withdraw .t}"));
    try t.expectEqualStrings("U.h.b U.h M.h M.h.b", try h.eval("run {pack forget .h}"));
    // Each window gets its events once, also when the content does it.
    _ = try h.eval("bind .h <Unmap> {lappend log U%W}; bind .h.b <Unmap> {lappend log U%W; pack .h; update}");
    try t.expectEqualStrings("U.h.b M.h M.h.b U.h", try h.eval("run {pack forget .h}"));
    // A window whose Map binding hides it again gets Unmap, and its
    // content gets no event.
    _ = try h.eval("bind .h.b <Unmap> {lappend log U%W}; pack .h; update; pack forget .h; update; bind .h <Map> {lappend log M%W; pack forget .h}");
    try t.expectEqualStrings("M.h U.h", try h.eval("run {pack .h}"));
}

// The results are the ones of wish 8.6.16 and 9.1.0.
test "callback: a window embedded in a text off the screen stays mapped until the text changes" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .o; text .o.t -width 10 -height 3; pack .o .o.t
        \\frame .o.t.f; button .o.t.f.b -text x; pack .o.t.f.b; button .o.s -text s
        \\.o.t window create end -window .o.t.f; .o.t window create end -window .o.s; update
        \\proc st {} { update; lmap w {.o.t .o.t.f .o.t.f.b .o.s} {winfo ismapped $w} }
    );
    try t.expectEqualStrings("1 1 1 1", try h.eval("st"));
    // `.o.s` is not in the window of the text, so it goes with the text.
    try t.expectEqualStrings("0 1 1 0", try h.eval("pack forget .o; st"));
    try t.expectEqualStrings("0 0 0 0", try h.eval(".o.t insert 1.0 x; st"));
    try t.expectEqualStrings("1 1 1 1", try h.eval("pack .o; st"));
    try t.expectEqualStrings("0 1 1 0", try h.eval("wm withdraw .; st"));
}
