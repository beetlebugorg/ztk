# The time of a frame of a canvas of many line and polygon items while it
# pans and zooms (docs/dev/drawing-api.md, step 6): polylines of 20 points
# and polygons of 6, spread over a region 40 times the view, panned 60
# times by xview and yview, zoomed 20 times by scale, and zoomed 20 times
# by the view (view zoom: the retained paint scales between paints).
# Use: ztk --headless bench/canvas-pan.tcl ?count? ?paint?
# paint: solid (the default), gradient, pattern, or stipple: the fill of
# each polygon.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set n [expr {$argc > 0 ? [lindex $argv 0] : 100000}]
set paint [expr {$argc > 1 ? [lindex $argv 1] : "solid"}]
wm geometry . 800x600
canvas .c -width 800 -height 600 -highlightthickness 0 -background white \
    -scrollregion {0 0 32000 24000} -xscrollincrement 1 -yscrollincrement 1
pack .c -fill both -expand 1
expr {srand(7)}
set fill {-fill #3366cc}
switch -- $paint {
    gradient {
        .c paint create g -type linear -from {0 0} -to {1 1} -stops {0 #ff3300 0.5 #ffee00 1 #0066ff}
        set fill {-fills {{paint g}}}
    }
    pattern {
        image create photo tile -width 8 -height 8
        tile put #cc3333 -to 0 0 4 4
        tile put #3333cc -to 4 4 8 8
        .c paint create g -type pattern -image tile
        set fill {-fills {{paint g}}}
    }
    stipple {
        set fill {-fill #3366cc -stipple gray50}
    }
}
set t0 [clock microseconds]
for {set i 0} {$i < $n} {incr i} {
    set x [expr {rand() * 32000}]
    set y [expr {rand() * 24000}]
    if {$i % 2 == 0} {
        set pts {}
        for {set k 0} {$k < 20} {incr k} {
            lappend pts [expr {$x + $k * 6}] [expr {$y + 20 * sin($k * 0.7)}]
        }
        .c create line {*}$pts -fill #222222 -width 1
    } else {
        set pts {}
        for {set k 0} {$k < 6} {incr k} {
            set a [expr {$k * 1.0472}]
            lappend pts [expr {$x + 30 * cos($a)}] [expr {$y + 30 * sin($a)}]
        }
        .c create polygon {*}$pts {*}$fill -outline #000000
    }
}
set create [expr {([clock microseconds] - $t0) / 1000.0}]
.c xview moveto 0.4
.c yview moveto 0.4
set t0 [clock microseconds]
update
set first [expr {([clock microseconds] - $t0) / 1000.0}]

proc stats {name times} {
    set times [lsort -integer $times]
    set m [llength $times]
    set med [expr {[lindex $times [expr {$m / 2}]] / 1000.0}]
    set p95 [expr {[lindex $times [expr {int($m * 0.95)}]] / 1000.0}]
    set max [expr {[lindex $times end] / 1000.0}]
    puts [format "%-6s median %7.2f ms  p95 %7.2f ms  max %7.2f ms" $name $med $p95 $max]
}

set pan {}
for {set k 0} {$k < 60} {incr k} {
    if {$k % 2 == 0} { .c xview scroll 24 units } else { .c yview scroll 18 units }
    lappend pan [lindex [time {update} 1] 0]
}
set zoom {}
for {set k 0} {$k < 20} {incr k} {
    set s [expr {$k < 10 ? 1.05 : 1 / 1.05}]
    .c scale all 16000 12000 $s $s
    lappend zoom [lindex [time {update} 1] 0]
}
# The zoom of the view, as a pinch or the wheel gives it: steps of 5%
# around the center, then the frame at rest.
set view {}
for {set k 0} {$k < 20} {incr k} {
    set s [expr {$k < 10 ? 1.05 : 1 / 1.05}]
    .c view zoom $s 400 300
    lappend view [lindex [time {update} 1] 0]
}
after 200
set rest [lindex [time {update} 1] 0]
puts [format "items %d, paint %s: create %.0f ms, first frame %.1f ms" $n $paint $create $first]
stats pan $pan
stats zoom $zoom
stats view $view
puts [format "rest   %7.2f ms" [expr {$rest / 1000.0}]]
exit
