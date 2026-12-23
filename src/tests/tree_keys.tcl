# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The keys, the clicks, and the drags of a ttk::treeview in Tk 9.1, with
# the results of wish 9.1.0 on X11 (ztk#2523). The file runs in wish 9.1
# too: it prints one line for each case with another result, and its
# result is the count of these cases (src/tests/treeview.zig).
set ::failed 0
set ::tm 1000
set ::ev {}

proc case {name type mode script want} {
    destroy .v
    ttk::treeview .v -columns {c1 c2} -height 5 -selectmode $mode -selecttype $type
    foreach {p i o} {{} a 1 a a1 1 a a2 0 a2 a2x 1 {} b 0 b b1 1 {} c 1 {} d 1 d d1 1 {} e 1 {} f 1 {} g 1} {
        .v insert $p end -id $i -text $i -open $o
    }
    foreach e {Select Open Close Focus} {bind .v <<Treeview$e>> "lappend ::ev $e"}
    pack .v; update; focus -force .v; update; set ::ev {}
    # wish keeps the item of the last key of each tree view.
    array set ::ttk::treeview::State {current {} currentCell {}}
    if {[catch {uplevel #0 $script} got]} {set got "error: $got"}
    set got [string map {\n \\n} $got]
    if {$got ne $want} {puts "FAIL $name $type $mode: got {$got}, want {$want}"; incr ::failed}
}
# The state of the tree: the focus, the selection (the cells sorted), the anchor, the first
# row, and the events since the last call.
proc st {} {
    update
    set r [list [.v focus] [.v selection] [.v selection anchor]]
    if {[.v cget -selecttype] eq "cell"} {set r [list [.v focus] [.v cellfocus] [lsort [.v cellselection]] [.v cellselection anchor]]}
    foreach i {a a1 a2 a2x b b1 c d d1 e f g} {if {[.v bbox $i] ne ""} break}
    lappend r $i $::ev; set ::ev {}
    return $r
}
proc key {args} {set r {}; foreach k $args {event generate .v <$k>; lappend r [st]}; return $r}
proc go {i} {.v focus $i; .v selection set [list $i]; st; return}
proc xy {i c} {.v see $i; update; lassign [.v bbox $i $c] x y w h; list [expr {$x + $w - 4}] [expr {$y + $h / 2}]}
proc click {i c {n 1} {mods {}}} {
    lassign [xy $i $c] x y; incr ::tm 5000
    for {set k 0} {$k < $n} {incr k} {
        event generate .v <${mods}ButtonPress-1> -x $x -y $y -time $::tm; incr ::tm 20
        event generate .v <${mods}ButtonRelease-1> -x $x -y $y -time $::tm; incr ::tm 20
    }
    st
}
proc drag {i c args} {
    lassign [xy $i $c] x y
    event generate .v <ButtonPress-1> -x $x -y $y -time [incr ::tm 5000]
    set r [list [st]]
    foreach {j d} $args {
        lassign [.v bbox $j $d] x y w h; incr x [expr {$w - 4}]; incr y [expr {$h / 2}]
        event generate .v <B1-Motion> -x $x -y $y -time [incr ::tm 50]
        lappend r [st]
    }
    event generate .v <ButtonRelease-1> -x $x -y $y -time [incr ::tm 50]
    return $r
}

# The points of the issue.
case shift-home-no-focus cell extended {key Shift-Home} {{{} {a #0} {{a #0}} {a #0} a {Select Focus}}}
case shift-home-run cell extended {key Shift-Down Shift-Home Shift-Down Right} {{{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a Select} {{} {a1 #0} {{a1 #0} {a2 #0}} {a1 #0} a Select} {{} {a1 c1} {{a1 c1}} {a1 #1} a {Select Focus}}}
case focus-empty cell extended {key Down} {{{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}}}
case page item extended {go b; key Next Next Prior Prior Prior} {{f f f d {Select Focus}} {g g g d {Select Focus}} {c c c a {Select Focus}} {a a a a {Select Focus}} {a a a a Select}}
case drag item extended {drag a #0 a1 #0 b c1 a #0} {{a a a a {Select Focus}} {a {a a1} a a Select} {a {a a1 a2 a2x b} a a Select} {a a a a Select}}
case plus item extended {go c; key plus asterisk minus} {{c c {} a Open} {c c {} a Open} {c c {} a Close}}
case double item extended {click c #0 2} {c c c a {Select Focus Select}}

case keys item extended {go a; key Down Shift-Down Shift-Down Up space Left Left Right Right} {{a1 a1 a1 a {Select Focus}} {a1 {a1 a2} a1 a Select} {a1 {a1 a2 a2x b} a1 a Select} {a a a a {Select Focus}} {a {} a a Select} {a a a a {Close Select}} {a a a a {}} {a a a a {Open Select}} {a1 a1 a1 a {Select Focus}}}
case ends item extended {go d; key Home End Control-Home Control-End Shift-Home Control-Up Control-Down Shift-End} {{a a a a {Select Focus}} {g g g d {Select Focus}} {a a a a {Select Focus}} {g g g d {Select Focus}} {g {a a1 a2 a2x b b1 c d d1 e f g} g a Select} {a a a a {Select Focus}} {c c c a {Select Focus}} {c {c d d1 e f g} c d Select}}
case others item extended {go b; key Return Return Shift-space Control-space Control-Return Shift-Next Control-Next Control-Prior} {{b b {} a Open} {b b {} a Close} {b b {} a Select} {b {} b a Select} {b {} b a {}} {b b b a Select} {c c c a {Select Focus}} {a a a a {Select Focus}}}
case clicks item extended {list [click a1 #0] [click c c1 1 Shift-] [click a2 c2 1 Control-] [click b #0 1 Control-Shift-] [click b c1 2]} {{a1 a1 a1 a {Select Focus}} {a1 {a1 a2 a2x b b1 c} a1 a Select} {a2 {a1 a2x b b1 c} a2 a {Select Focus}} {b {a1 a2x b1 c} b a {Select Focus}} {b b b a {Open Select}}}
case drags item extended {drag c c2 a1 #0 c c1} {{c c c a {Select Focus}} {c {a1 a2 a2x b b1 c} c a Select} {c c c a Select}}
case keys cell extended {key Down Right Right Shift-Down Shift-Left Up Home End Control-Home Control-End} {{{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 c1} {{a1 c1}} {a1 #1} a {Select Focus}} {{} {a1 c2} {{a1 c2}} {a1 #2} a {Select Focus}} {{} {a1 c2} {{a1 c2} {a2 c2}} {a1 #2} a Select} {{} {a1 c2} {{a1 c1} {a1 c2} {a2 c1} {a2 c2}} {a1 #2} a Select} {{} {a c2} {{a c2}} {a #2} a {Select Focus}} {{} {a #0} {{a #0}} {a #0} a {Select Focus}} {{} {a c2} {{a c2}} {a #2} a {Select Focus}} {{} {a #0} {{a #0}} {a #0} a {Select Focus}} {{} {g c2} {{g c2}} {g #2} d {Select Focus}}}
case others cell extended {key Down Return Shift-Return space Shift-space Control-space Control-Right Control-Left Next Prior plus minus} {{{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a2 #0} {{a2 #0}} {a2 #0} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 #0} {} {a1 #0} a Select} {{} {a1 #0} {{a1 #0} {a1 c1} {a1 c2}} {a1 #0} a Select} {{} {a1 #0} {{a #0} {a1 #0} {a2 #0} {b #0} {c #0} {d #0} {d1 #0} {e #0} {f #0} {g #0}} {a1 #0} a Select} {{} {a1 c2} {{a1 c2}} {a1 #2} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {d1 #0} {{d1 #0}} {d1 #0} d {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a Open} {{} {a1 #0} {{a1 #0}} {a1 #0} a Close}}
case clicks cell extended {list [click a1 c1] [click c c2 1 Shift-] [click a2 #0 1 Control-] [click b c1 2] [click c #0 2]} {{{} {a1 c1} {{a1 c1}} {a1 #1} a {Select Focus}} {{} {a1 c1} {{a1 c1} {a1 c2} {a2 c1} {a2 c2} {a2x c1} {a2x c2} {b c1} {b c2} {b1 c1} {b1 c2} {c c1} {c c2}} {a1 #1} a Select} {{} {a2 #0} {{a1 c1} {a1 c2} {a2 #0} {a2 c1} {a2 c2} {a2x c1} {a2x c2} {b c1} {b c2} {b1 c1} {b1 c2} {c c1} {c c2}} {a2 #0} a {Select Focus}} {{} {b c1} {{b c1}} {b #1} a {Open Select Focus}} {{} {c #0} {{c #0}} {c #0} a1 {Select Focus Select}}}
case drags cell extended {drag c c2 a1 #0 b c1} {{{} {c c2} {{c c2}} {c #2} a {Select Focus}} {{} {c c2} {{a1 #0} {a1 c1} {a1 c2} {a2 #0} {a2 c1} {a2 c2} {a2x #0} {a2x c1} {a2x c2} {b #0} {b c1} {b c2} {b1 #0} {b1 c1} {b1 c2} {c #0} {c c1} {c c2}} {c #2} a Select} {{} {c c2} {{b c1} {b c2} {b1 c1} {b1 c2} {c c1} {c c2}} {c #2} a Select}}
case keys item browse {go a; key Down Shift-Down Shift-Down Up space Left Left Right Right} {{a1 a1 a1 a {Select Focus}} {a2 a2 a2 a {Select Focus}} {b b b a {Select Focus}} {a2 a2 a2 a {Select Focus}} {a2 a2 a2 a {}} {a a a a {Select Focus}} {a a a a {Close Select}} {a a a a {Open Select}} {a1 a1 a1 a {Select Focus}}}
case ends item browse {go d; key Home End Control-Home Control-End Shift-Home Control-Up Control-Down Shift-End} {{a a a a {Select Focus}} {g g g d {Select Focus}} {a a a a {Select Focus}} {g g g d {Select Focus}} {a a a a {Select Focus}} {a a a a Select} {c c c a {Select Focus}} {g g g d {Select Focus}}}
case others item browse {go b; key Return Return Shift-space Control-space Control-Return Shift-Next Control-Next Control-Prior} {{b b {} a Open} {b b {} a Close} {b b {} a {}} {b b {} a {}} {b b {} a {}} {b b b a Select} {c c c a {Select Focus}} {a a a a {Select Focus}}}
case clicks item browse {list [click a1 #0] [click c c1 1 Shift-] [click a2 c2 1 Control-] [click b #0 1 Control-Shift-] [click b c1 2]} {{a1 a1 a1 a {Select Focus}} {a1 a1 a1 a {}} {a1 a1 a1 a {}} {a1 a1 a1 a {}} {b b b a {Open Select Focus}}}
case drags item browse {drag c c2 a1 #0 c c1} {{c c c a {Select Focus}} {a1 a1 c a {Select Focus}} {c c c a {Select Focus}}}
case keys cell browse {key Down Right Right Shift-Down Shift-Left Up Home End Control-Home Control-End} {{{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 c1} {{a1 c1}} {a1 #1} a {Select Focus}} {{} {a1 c2} {{a1 c2}} {a1 #2} a {Select Focus}} {{} {a2 c2} {{a2 c2}} {a2 #2} a {Select Focus}} {{} {a2 c1} {{a2 c1}} {a2 #1} a {Select Focus}} {{} {a1 c1} {{a1 c1}} {a1 #1} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 c2} {{a1 c2}} {a1 #2} a {Select Focus}} {{} {a #0} {{a #0}} {a #0} a {Select Focus}} {{} {g c2} {{g c2}} {g #2} d {Select Focus}}}
case others cell browse {key Down Return Shift-Return space Shift-space Control-space Control-Right Control-Left Next Prior plus minus} {{{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a2 #0} {{a2 #0}} {a2 #0} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {}} {{} {a1 c2} {{a1 c2}} {a1 #2} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {d1 #0} {{d1 #0}} {d1 #0} d {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a Open} {{} {a1 #0} {{a1 #0}} {a1 #0} a Close}}
case clicks cell browse {list [click a1 c1] [click c c2 1 Shift-] [click a2 #0 1 Control-] [click b c1 2] [click c #0 2]} {{{} {a1 c1} {{a1 c1}} {a1 #1} a {Select Focus}} {{} {a1 c1} {{a1 c1}} {a1 #1} a {}} {{} {a1 c1} {{a1 c1}} {a1 #1} a {}} {{} {b c1} {{b c1}} {b #1} a {Open Select Focus}} {{} {c #0} {{c #0}} {c #0} a1 {Select Focus Select}}}
case drags cell browse {drag c c2 a1 #0 b c1} {{{} {c c2} {{c c2}} {c #2} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {c #2} a {Select Focus}} {{} {b c1} {{b c1}} {c #2} a {Select Focus}}}
case keys item single {go a; key Down Shift-Down Shift-Down Up space Left Left Right Right} {{a1 a1 a1 a {Select Focus}} {a2 a2 a2 a {Select Focus}} {b b b a {Select Focus}} {a2 a2 a2 a {Select Focus}} {a2 {} a2 a Select} {a a a a {Select Focus}} {a a a a {Close Select}} {a a a a {Open Select}} {a1 a1 a1 a {Select Focus}}}
case ends item single {go d; key Home End Control-Home Control-End Shift-Home Control-Up Control-Down Shift-End} {{a a a a {Select Focus}} {g g g d {Select Focus}} {a a a a {Select Focus}} {g g g d {Select Focus}} {a a a a {Select Focus}} {a a a a Select} {c c c a {Select Focus}} {g g g d {Select Focus}}}
case others item single {go b; key Return Return Shift-space Control-space Control-Return Shift-Next Control-Next Control-Prior} {{b b {} a Open} {b b {} a Close} {b b {} a {}} {b {} b a Select} {b {} b a {}} {b b b a Select} {c c c a {Select Focus}} {a a a a {Select Focus}}}
case clicks item single {list [click a1 #0] [click c c1 1 Shift-] [click a2 c2 1 Control-] [click b #0 1 Control-Shift-] [click b c1 2]} {{a1 a1 a1 a {Select Focus}} {c c c a {Select Focus}} {a2 {a2 c} a2 a {Select Focus}} {b {a2 b c} b a {Select Focus}} {b b b a {Open Select}}}
case drags item single {drag c c2 a1 #0 c c1} {{c c c a {Select Focus}} {c c c a {}} {c c c a {}}}
case keys cell single {key Down Right Right Shift-Down Shift-Left Up Home End Control-Home Control-End} {{{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 c1} {{a1 c1}} {a1 #1} a {Select Focus}} {{} {a1 c2} {{a1 c2}} {a1 #2} a {Select Focus}} {{} {a2 c2} {{a2 c2}} {a2 #2} a {Select Focus}} {{} {a2 c1} {{a2 c1}} {a2 #1} a {Select Focus}} {{} {a1 c1} {{a1 c1}} {a1 #1} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 c2} {{a1 c2}} {a1 #2} a {Select Focus}} {{} {a #0} {{a #0}} {a #0} a {Select Focus}} {{} {g c2} {{g c2}} {g #2} d {Select Focus}}}
case others cell single {key Down Return Shift-Return space Shift-space Control-space Control-Right Control-Left Next Prior plus minus} {{{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a2 #0} {{a2 #0}} {a2 #0} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 #0} {} {a1 #0} a Select} {{} {a1 #0} {} {a1 #0} a {}} {{} {a1 #0} {} {a1 #0} a {}} {{} {a1 c2} {{a1 c2}} {a1 #2} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {d1 #0} {{d1 #0}} {d1 #0} d {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a {Select Focus}} {{} {a1 #0} {{a1 #0}} {a1 #0} a Open} {{} {a1 #0} {{a1 #0}} {a1 #0} a Close}}
case clicks cell single {list [click a1 c1] [click c c2 1 Shift-] [click a2 #0 1 Control-] [click b c1 2] [click c #0 2]} {{{} {a1 c1} {{a1 c1}} {a1 #1} a {Select Focus}} {{} {c c2} {{c c2}} {c #2} a {Select Focus}} {{} {a2 #0} {{a2 #0} {c c2}} {a2 #0} a {Select Focus}} {{} {b c1} {{b c1}} {b #1} a {Open Select Focus}} {{} {c #0} {{c #0}} {c #0} a1 {Select Focus Select}}}
case drags cell single {drag c c2 a1 #0 b c1} {{{} {c c2} {{c c2}} {c #2} a {Select Focus}} {{} {c c2} {{c c2}} {c #2} a {}} {{} {c c2} {{c c2}} {c #2} a {}}}
case keys item multiple {go a; key Down Shift-Down Shift-Down Up space Left Left Right Right} {{a1 a {} a Focus} {a2 {a a2} a2 a {Select Focus}} {a2 {a a2 a2x b} a2 a Select} {a1 {a a2 a2x b} a2 a Focus} {a1 {a a1 a2 a2x b} a1 a Select} {a {a a1 a2 a2x b} a1 a Focus} {a {a a1 a2 a2x b} a1 a Close} {a {a a1 a2 a2x b} a1 a Open} {a1 {a a1 a2 a2x b} a1 a Focus}}
case ends item multiple {go d; key Home End Control-Home Control-End Shift-Home Control-Up Control-Down Shift-End} {{a d {} a Focus} {g d {} d Focus} {a d {} a Focus} {g d {} d Focus} {a {a d} a a {Select Focus}} {a {a d} a a {}} {c {a d} a a Focus} {c {a a1 a2 a2x b b1 c d d1 e f g} a d Select}}
case others item multiple {go b; key Return Return Shift-space Control-space Control-Return Shift-Next Control-Next Control-Prior} {{b b {} a Open} {b b {} a Close} {b b {} a Select} {b {} b a Select} {b {} b a {}} {b {} b a {}} {c {} b a Focus} {a {} b a Focus}}
case clicks item multiple {list [click a1 #0] [click c c1 1 Shift-] [click a2 c2 1 Control-] [click b #0 1 Control-Shift-] [click b c1 2]} {{a1 a1 a1 a {Select Focus}} {a1 {a1 a2 a2x b b1 c} a1 a Select} {a2 {a1 a2x b b1 c} a2 a {Select Focus}} {b {a1 a2x b1 c} b a {Select Focus}} {b {a1 a2x b b1 c} b a {Open Select}}}
case drags item multiple {drag c c2 a1 #0 c c1} {{c c c a {Select Focus}} {c c c a {}} {c c c a {}}}
case keys cell multiple {key Down Right Right Shift-Down Shift-Left Up Home End Control-Home Control-End} {{{} {a1 #0} {} {} a Focus} {{} {a1 c1} {} {} a Focus} {{} {a1 c2} {} {} a Focus} {{} {a2 c2} {{a2 c2}} {a2 #2} a {Select Focus}} {{} {a2 c2} {{a2 c1} {a2 c2}} {a2 #2} a Select} {{} {a1 c2} {{a2 c1} {a2 c2}} {a2 #2} a Focus} {{} {a1 #0} {{a2 c1} {a2 c2}} {a2 #2} a Focus} {{} {a1 c2} {{a2 c1} {a2 c2}} {a2 #2} a Focus} {{} {a #0} {{a2 c1} {a2 c2}} {a2 #2} a Focus} {{} {g c2} {{a2 c1} {a2 c2}} {a2 #2} d Focus}}
case others cell multiple {key Down Return Shift-Return space Shift-space Control-space Control-Right Control-Left Next Prior plus minus} {{{} {a1 #0} {} {} a Focus} {{} {a2 #0} {} {} a Focus} {{} {a1 #0} {} {} a Focus} {{} {a1 #0} {{a1 #0}} {a1 #0} a Select} {{} {a1 #0} {{a1 #0} {a1 c1} {a1 c2}} {a1 #0} a Select} {{} {a1 #0} {{a #0} {a1 #0} {a2 #0} {b #0} {c #0} {d #0} {d1 #0} {e #0} {f #0} {g #0}} {a1 #0} a Select} {{} {a1 c2} {{a #0} {a1 #0} {a2 #0} {b #0} {c #0} {d #0} {d1 #0} {e #0} {f #0} {g #0}} {a1 #0} a Focus} {{} {a1 #0} {{a #0} {a1 #0} {a2 #0} {b #0} {c #0} {d #0} {d1 #0} {e #0} {f #0} {g #0}} {a1 #0} a Focus} {{} {d1 #0} {{a #0} {a1 #0} {a2 #0} {b #0} {c #0} {d #0} {d1 #0} {e #0} {f #0} {g #0}} {a1 #0} d Focus} {{} {a1 #0} {{a #0} {a1 #0} {a2 #0} {b #0} {c #0} {d #0} {d1 #0} {e #0} {f #0} {g #0}} {a1 #0} a Focus} {{} {a1 #0} {{a #0} {a1 #0} {a2 #0} {b #0} {c #0} {d #0} {d1 #0} {e #0} {f #0} {g #0}} {a1 #0} a Open} {{} {a1 #0} {{a #0} {a1 #0} {a2 #0} {b #0} {c #0} {d #0} {d1 #0} {e #0} {f #0} {g #0}} {a1 #0} a Close}}
case clicks cell multiple {list [click a1 c1] [click c c2 1 Shift-] [click a2 #0 1 Control-] [click b c1 2] [click c #0 2]} {{{} {a1 c1} {{a1 c1}} {a1 #1} a {Select Focus}} {{} {a1 c1} {{a1 c1} {a1 c2} {a2 c1} {a2 c2} {a2x c1} {a2x c2} {b c1} {b c2} {b1 c1} {b1 c2} {c c1} {c c2}} {a1 #1} a Select} {{} {a2 #0} {{a1 c1} {a1 c2} {a2 #0} {a2 c1} {a2 c2} {a2x c1} {a2x c2} {b c1} {b c2} {b1 c1} {b1 c2} {c c1} {c c2}} {a2 #0} a {Select Focus}} {{} {b c1} {{a1 c1} {a1 c2} {a2 #0} {a2 c1} {a2 c2} {a2x c1} {a2x c2} {b c2} {b1 c1} {b1 c2} {c c1} {c c2}} {b #1} a {Open Select Focus}} {{} {c #0} {{a1 c1} {a1 c2} {a2 #0} {a2 c1} {a2 c2} {a2x c1} {a2x c2} {b c2} {b1 c1} {b1 c2} {c c1} {c c2}} {c #0} a1 {Select Focus Select}}}
case drags cell multiple {drag c c2 a1 #0 b c1} {{{} {c c2} {{c c2}} {c #2} a {Select Focus}} {{} {c c2} {{c c2}} {c #2} a {}} {{} {c c2} {{c c2}} {c #2} a {}}}
case keys item none {go a; key Down Shift-Down Shift-Down Up space Left Left Right Right} {{a1 a {} a Focus} {a2 a {} a Focus} {b a {} a Focus} {a2 a {} a Focus} {a2 a {} a {}} {a a {} a Focus} {a a {} a Close} {a a {} a Open} {a1 a {} a Focus}}
case ends item none {go d; key Home End Control-Home Control-End Shift-Home Control-Up Control-Down Shift-End} {{a d {} a Focus} {g d {} d Focus} {a d {} a Focus} {g d {} d Focus} {a d {} a Focus} {a d {} a {}} {c d {} a Focus} {g d {} d Focus}}
case others item none {go b; key Return Return Shift-space Control-space Control-Return Shift-Next Control-Next Control-Prior} {{b b {} a Open} {b b {} a Close} {b b {} a {}} {b b {} a {}} {b b {} a {}} {b b {} a {}} {c b {} a Focus} {a b {} a Focus}}
case clicks item none {list [click a1 #0] [click c c1 1 Shift-] [click a2 c2 1 Control-] [click b #0 1 Control-Shift-] [click b c1 2]} {{a1 {} {} a Focus} {a1 {} {} a {}} {a1 {} {} a {}} {a1 {} {} a {}} {b {} {} a {Open Focus}}}
case drags item none {drag c c2 a1 #0 c c1} {{c {} {} a Focus} {c {} {} a {}} {c {} {} a {}}}
case keys cell none {key Down Right Right Shift-Down Shift-Left Up Home End Control-Home Control-End} {{{} {a1 #0} {} {} a Focus} {{} {a1 c1} {} {} a Focus} {{} {a1 c2} {} {} a Focus} {{} {a2 c2} {} {} a Focus} {{} {a2 c1} {} {} a Focus} {{} {a1 c1} {} {} a Focus} {{} {a1 #0} {} {} a Focus} {{} {a1 c2} {} {} a Focus} {{} {a #0} {} {} a Focus} {{} {g c2} {} {} d Focus}}
case others cell none {key Down Return Shift-Return space Shift-space Control-space Control-Right Control-Left Next Prior plus minus} {{{} {a1 #0} {} {} a Focus} {{} {a2 #0} {} {} a Focus} {{} {a1 #0} {} {} a Focus} {{} {a1 #0} {} {} a {}} {{} {a1 #0} {} {} a {}} {{} {a1 #0} {} {} a {}} {{} {a1 c2} {} {} a Focus} {{} {a1 #0} {} {} a Focus} {{} {d1 #0} {} {} d Focus} {{} {a1 #0} {} {} a Focus} {{} {a1 #0} {} {} a Open} {{} {a1 #0} {} {} a Close}}
case clicks cell none {list [click a1 c1] [click c c2 1 Shift-] [click a2 #0 1 Control-] [click b c1 2] [click c #0 2]} {{{} {a1 c1} {} {} a Focus} {{} {a1 c1} {} {} a {}} {{} {a1 c1} {} {} a {}} {{} {b c1} {} {} a {Open Focus}} {{} {c #0} {} {} a1 Focus}}
case drags cell none {drag c c2 a1 #0 b c1} {{{} {c c2} {} {} a Focus} {{} {c c2} {} {} a {}} {{} {c c2} {} {} a {}}}

case left-no-focus item extended {key Left Right} {{a a a a {Close Select Focus}} {a a a a {Open Select}}}
case closes-focus item extended {.v item a2 -open 1; .v focus a2x; .v selection set a2x; st; .v focus a2; key Left; set r [st]; .v item a2 -open 1; .v focus a2x; st; lappend r [.v focus]} {a2 a2 a2 a {} a2x}
case focus-by-script item extended {go a; key Control-Home; .v selection set a1; .v selection anchor a1; .v focus a1; key Shift-Down Shift-End} {{a1 a1 a1 a {Select Focus Select}} {a1 {a1 a2} a1 a Select}}
case disabled item extended {go a; .v state disabled; list [key Down Next plus] [click c #0]} {{{a a {} a {}} {a a {} a {}} {a a {} a {}}} {a a {} a {}}}
case gone item extended {bind .v <<TreeviewOpen>> {.v delete b}; go b; key Right; .v exists b} {0}
destroy .v
set ::failed
