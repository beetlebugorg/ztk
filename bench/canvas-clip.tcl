# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The time of a frame of a star polygon of N points clipped by another of
# N points with -clip (ztk#1257), with no clip, and of a canvas with one
# small rectangle.
#
#   ztk --headless bench/canvas-clip.tcl ?N?
set n [expr {[llength $argv] ? [lindex $argv 0] : 1000}]
canvas .c -width 800 -height 800 -bg white -highlightthickness 0
pack .c
proc star {cx cy r0 r1 n ph} {
    set pts {}
    for {set i 0} {$i < $n} {incr i} {
        set a [expr {$ph + 6.283185307 * $i / $n}]
        set r [expr {$i % 2 ? $r0 : $r1}]
        lappend pts [expr {$cx + $r * cos($a)}] [expr {$cy + $r * sin($a)}]
    }
    return $pts
}
.c create polygon [star 400 400 300 380 $n 0.0] -fill black -tags clip
.c create polygon [star 400 400 200 390 $n 0.01] -fill red -clip clip
update
set t0 [clock microseconds]
set k 10
for {set i 0} {$i < $k} {incr i} {
    .c itemconfigure 2 -fill [expr {$i % 2 ? "red" : "blue"}]
    update
}
puts "n=$n frame=[expr {([clock microseconds] - $t0) / $k / 1000.0}] ms"
.c itemconfigure 2 -clip {}
update
set t0 [clock microseconds]
for {set i 0} {$i < $k} {incr i} {
    .c itemconfigure 2 -fill [expr {$i % 2 ? "red" : "blue"}]
    update
}
puts "n=$n noclip=[expr {([clock microseconds] - $t0) / $k / 1000.0}] ms"
.c delete all
.c create rectangle 0 0 10 10 -fill red
update
set t0 [clock microseconds]
for {set i 0} {$i < $k} {incr i} {
    .c itemconfigure 3 -fill [expr {$i % 2 ? "red" : "blue"}]
    update
}
puts "empty canvas, one small rect=[expr {([clock microseconds] - $t0) / $k / 1000.0}] ms"
exit
