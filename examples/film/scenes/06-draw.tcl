# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 6. Draw: a vector editor. A concept mock-up: it looks like an app and only
# plays a demo.

proc sceneDraw {} {
    set c [stage #2b2b2b]
    $c create rectangle 0 0 64 720 -fill #1e1e1e -outline ""
    foreach t {"\u25b2" "\u25a1" "\u25cb" "\u270e" "T" "\u2726"} y {40 100 160 220 280 340} { $c create text 32 $y -text $t -fill #d4d4d4 -font {Helvetica 20} }
    $c create rectangle 1060 0 1280 720 -fill #1e1e1e -outline ""
    $c create text 1080 30 -anchor w -text "Layers" -fill white -font {Helvetica 14 bold}
    $c create rectangle 160 60 960 660 -fill white -outline ""
    $c create text 160 48 -anchor sw -text "Poster.ztv  -  100%" -fill #bbbbbb -font {Helvetica 11}
    set ::drawLayers 0
    drawStep $c 0
}
proc drawLayer {c name col} {
    set y [expr {64 + $::drawLayers * 40}]
    $c create rectangle 1072 $y 1268 [expr {$y+32}] -fill #2d2d2d -outline ""
    $c create rectangle 1080 [expr {$y+8}] 1096 [expr {$y+24}] -fill $col -outline ""
    $c create text 1106 [expr {$y+16}] -anchor w -text $name -fill #e0e0e0 -font {Helvetica 12}
    incr ::drawLayers
}
proc drawStep {c n} {
    switch $n {
        0 { for {set k 0} {$k < 600} {incr k 10} { $c create rectangle 160 [expr {60+$k}] 960 [expr {70+$k}] -fill [hsv [expr {0.6 + $k/2400.0}] 0.6 [expr {0.98 - $k/1500.0}]] -outline "" }; drawLayer $c Background #4a6fe3 }
        1 {
            set pts {}
            for {set j 0} {$j < 10} {incr j} { set r [expr {$j % 2 ? 70 : 170}]; set a [expr {$j * 3.14159 / 5 - 1.5708}]; lappend pts [expr {560 + $r*cos($a)}] [expr {300 + $r*sin($a)}] }
            $c create polygon $pts -fill #ffd166 -outline #f4a261 -width 4 -tags star
            drawLayer $c Star #ffd166
        }
        2 { $c create oval 250 420 450 620 -fill #ef476f -outline "" ; $c create oval 690 430 870 610 -fill #06d6a0 -outline ""; drawLayer $c Circles #ef476f }
        3 { set ::curve {}; drawCurve $c 0; drawLayer $c Path #ffffff }
        4 { $c create text 560 560 -text "ztk" -fill white -font {Helvetica 72 bold}; drawLayer $c Title #ffffff }
        5 {
            lassign [$c bbox star] x0 y0 x1 y1
            $c create rectangle $x0 $y0 $x1 $y1 -outline #18a0fb -width 2 -dash {6 4}
            foreach {x y} [list $x0 $y0 $x1 $y0 $x0 $y1 $x1 $y1] { $c create rectangle [expr {$x-6}] [expr {$y-6}] [expr {$x+6}] [expr {$y+6}] -fill white -outline #18a0fb -width 2 }
            spin $c 0
        }
        default return
    }
    later 600 [list drawStep $c [incr n]]
}
proc drawCurve {c i} {
    if {$i > 60} return
    set t [expr {$i / 60.0}]
    lappend ::curve [expr {190 + 740 * $t}] [expr {200 + 120 * sin($t * 9)}]
    $c delete curve
    if {[llength $::curve] >= 4} { $c create line $::curve -fill white -width 6 -smooth 1 -capstyle round -tags curve }
    later 10 [list drawCurve $c [incr i]]
}
proc spin {c n} {
    $c itemconfigure star -fill [hsv [expr {0.12 + $n * 0.01}] 0.7 1.0]
    later 30 [list spin $c [incr n]]
}
