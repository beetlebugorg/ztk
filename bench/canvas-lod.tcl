# The time of a frame of a canvas whose items are under one device pixel
# (ztk#1269): N items of one kind on a square grid of 100 units, at a zoom
# of 1/64, panned 40 times and zoomed 20 times by the view. A change of an
# item before each pan paints all of the items again.
# Use: ztk --headless bench/canvas-lod.tcl ?count? ?kind ...?
# kind: rectangle, polygon, line, path, or text (each of them by default).
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set n [expr {$argc > 0 ? [lindex $argv 0] : 100000}]
set kinds [lrange $argv 1 end]
if {$kinds eq {}} { set kinds {rectangle polygon line path text} }
wm geometry . 800x600
canvas .c -width 800 -height 600 -highlightthickness 0 -background white
pack .c -fill both -expand 1
set side [expr {int(ceil(sqrt($n)))}]

proc make {kind x y} {
    switch -- $kind {
        rectangle { .c create rectangle $x $y [expr {$x + 40}] [expr {$y + 40}] -fill #3366cc -outline {} }
        polygon {
            set pts {}
            for {set k 0} {$k < 12} {incr k} {
                lappend pts [expr {$x + 20 + 20 * cos($k * 0.5236)}] [expr {$y + 20 + 20 * sin($k * 0.5236)}]
            }
            .c create polygon {*}$pts -fill #3366cc -outline {}
        }
        line {
            set pts {}
            for {set k 0} {$k < 20} {incr k} {
                lappend pts [expr {$x + $k * 2}] [expr {$y + 20 + 15 * sin($k * 0.7)}]
            }
            .c create line {*}$pts -fill #222222
        }
        path { .c create path "M $x $y c 20 0 40 20 40 40 h -40 z" -fill #3366cc -outline {} }
        text { .c create text $x $y -anchor nw -text abc -fill #222222 }
        default { error "bad kind \"$kind\": must be rectangle, polygon, line, path, or text" }
    }
}

proc stats {kind name times} {
    set times [lsort -integer $times]
    set m [llength $times]
    puts [format "%-10s %-6s median %8.2f ms  p95 %8.2f ms" $kind $name \
        [expr {[lindex $times [expr {$m / 2}]] / 1000.0}] \
        [expr {[lindex $times [expr {int($m * 0.95)}]] / 1000.0}]]
}

foreach kind $kinds {
    .c delete all
    .c view zoom 1
    for {set i 0} {$i < $n} {incr i} {
        make $kind [expr {($i % $side) * 100}] [expr {($i / $side) * 100}]
    }
    .c create rectangle 0 0 10 10 -tags probe -fill red -outline {}
    .c view zoom [expr {1.0 / 64}]
    .c view center [expr {$side * 50}] [expr {$side * 50}]
    puts [format "%-10s %-6s %15.2f ms  (%d items)" $kind first [expr {[lindex [time update 1] 0] / 1000.0}] $n]
    set pan {}
    for {set k 0} {$k < 40} {incr k} {
        .c move probe 1 0
        .c view center [expr {$side * 50 + ($k % 8) * 64}] [expr {$side * 50}]
        lappend pan [lindex [time update 1] 0]
    }
    stats $kind pan $pan
    set zoom {}
    for {set k 0} {$k < 20} {incr k} {
        .c move probe 1 0
        .c view zoom [expr {$k < 10 ? 1.03 : 1 / 1.03}] 400 300
        lappend zoom [lindex [time update 1] 0]
    }
    stats $kind zoom $zoom
}
exit
