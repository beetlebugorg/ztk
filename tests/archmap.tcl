# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! Drives the architecture map with real clicks and keys (tests/archmap.sh).
#! The clock of the animations stands still in the headless backend, so
#! `wait` moves it 20 ms for each frame.

set now 1000
ztk::clock set 1000
proc wait {} {
    set n 0
    while {$map::moving && [incr n] < 100} { ztk::clock set [incr ::now 20]; after 13; update }
    update
}
set bad 0
proc is {what got want} {
    if {$got ne $want} { puts "FAIL $what: $got, not $want"; set ::bad 1 }
}
proc press {x y} { ztk::inject . press 1 $x $y; ztk::inject . release 1 $x $y; wait }
proc bgerror text { puts "FAIL $text"; set ::bad 1 }

update
lassign [dict get [lindex [map::layout /] 0] read] x0 y0
set x [expr {int($x0) + 40}]
set y [expr {int($y0) + 40 + [winfo y .map]}]
ztk::inject . motion $x $y
update
is "the box below the pointer" $map::hot read
press $x $y
is "a click opens the folder" $map::at read
is "the path has a way back" [.bar.b0 cget -text] Toy
ztk::inject . key Escape
wait
is "Escape goes back" $map::at /
ztk::inject . key Right
ztk::inject . key Right
update
is "the arrow keys go from box to box" $map::hot draw
ztk::inject . key Return
wait
is "Return on a sheet stays" $map::at /
map::go read
wait
.bar.b0 invoke
wait
is "the path goes back" $map::at /
map::go read
wait
press 5 [expr {[winfo y .map] + 300}]
is "a click beside the folder goes back" $map::at /

# Each box is on the page, and no two boxes are on the same place.
foreach level {/ read} {
    map::arrive $level
    update
    lassign [map::stage] a b c d
    set done {}
    dict for {p r} [lindex [map::layout $level] 0] {
        lassign $r x0 y0 x1 y1
        is "$p is on the page" [expr {$x0 >= $a && $x1 <= $c && $y1 <= $d}] 1
        foreach o $done {
            lassign $o u0 v0 u1 v1
            is "$p has its own place" [expr {$x0 >= $u1 || $u0 >= $x1 || $y0 - 26 >= $v1 || $v0 - 26 >= $y1}] 1
        }
        lappend done $r
    }
}
exit $bad
