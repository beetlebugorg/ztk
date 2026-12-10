# The time of one scroll step of a long list (docs/dev/scroll-containers.md):
# the workaround of ztk#767, a canvas with a window item that holds a flex
# column of 500 rows, moved 40 pixels by yview, 60 times.
# Use: ztk --headless bench/scroll-step.tcl
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
wm geometry . 400x600
canvas .c -yscrollincrement 1 -highlightthickness 0
pack .c -fill both -expand 1
frame .c.f
ztk::style add {Frame.col { display: flex; flex-direction: column; } Frame.row { display: flex; gap: 8px; padding: 6px; }}
ztk::class .c.f add col
for {set i 0} {$i < 500} {incr i} {
    frame .c.f.r$i
    ztk::class .c.f.r$i add row
    label .c.f.r$i.a -text "Row $i"
    label .c.f.r$i.b -text "Some detail text for row $i"
    button .c.f.r$i.c -text Open
}
.c create window 0 0 -window .c.f -anchor nw -width 400
update
.c configure -scrollregion [.c bbox all]
update
set times {}
for {set k 0} {$k < 60} {incr k} {
    .c yview scroll 40 units
    lappend times [lindex [time {update} 1] 0]
}
set times [lsort -integer $times]
puts "rows 500, step 40 px: median [expr {[lindex $times 30] / 1000.0}] ms, p95 [expr {[lindex $times 56] / 1000.0}] ms"
exit
