# The time of a frame of a canvas of many text items while the view zooms
# and the text turns (ztk#2385): items of short words at random places,
# zoomed by the view from 0.25x to 8x and back in steps of 10%, then
# turned from 0 to 360 degrees in steps of 10 by -angle.
# Use: ztk --headless bench/canvas-text-zoom.tcl ?count?
# With ZTK_FRAME_STATS=1 the end gives the glyph rasterizations and the
# atlas restarts of the run.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set n [expr {$argc > 0 ? [lindex $argv 0] : 10000}]
wm geometry . 800x600
canvas .c -width 800 -height 600 -highlightthickness 0 -background white
pack .c -fill both -expand 1
expr {srand(7)}
set words {alpha beta gamma delta canvas glyph zoom turn atlas frame}
for {set i 0} {$i < $n} {incr i} {
    .c create text [expr {rand() * 800}] [expr {rand() * 600}] \
        -text [lindex $words [expr {$i % 10}]] -font {Helvetica 10} -tags t
}
update

proc stats {name times} {
    set times [lsort -integer $times]
    set m [llength $times]
    set p50 [expr {[lindex $times [expr {$m / 2}]] / 1000.0}]
    set p99 [expr {[lindex $times [expr {int($m * 0.99)}]] / 1000.0}]
    set max [expr {[lindex $times end] / 1000.0}]
    puts [format "%-5s frames %3d  p50 %7.2f ms  p99 %7.2f ms  max %7.2f ms" \
        $name $m $p50 $p99 $max]
}

# Zoom out to 0.25x, in to 8x, and back to 1x.
set zoom {}
set z 1.0
foreach {f until} {0.9 0.25 1.1 8.0 0.9 1.0} {
    while {($f < 1 && $z * $f >= $until) || ($f > 1 && $z * $f <= $until)} {
        set z [expr {$z * $f}]
        .c view zoom $f 400 300
        lappend zoom [lindex [time {update} 1] 0]
    }
}
set turn {}
for {set a 10} {$a <= 360} {incr a 10} {
    .c itemconfigure t -angle $a
    lappend turn [lindex [time {update} 1] 0]
}
puts "items $n"
stats zoom $zoom
stats turn $turn
destroy .
