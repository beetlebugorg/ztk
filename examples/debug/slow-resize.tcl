# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A slow resize: the window draws a chart again at each <Configure>
# event, and each draw makes 20,000 canvas items again.
# ZTK_FRAME_STATS=1 prints the time of each stage of the frames at the
# exit of the event loop, and a line for each frame over 100 ms.
# Use: ZTK_FRAME_STATS=1 ztk --headless --exit-after-frames 1 slow-resize.tcl ?bug|fix? ?STEPS?
# STEPS is the count of steps of the curve (default 20,000).
wm title . Chart
canvas .c -width 400 -height 240
pack .c -fill both -expand 1
set n [expr {[llength $argv] > 1 ? [lindex $argv 1] : 20000}]
# The points of the chart: COUNT steps across the width of the canvas.
proc points {count} {
    set w [winfo width .c]
    set h [winfo height .c]
    set pts {}
    for {set k 0} {$k < $count} {incr k} {
        set i [expr {$k * $::n / $count}]
        lappend pts [expr {$k * $w / double($count)}] [expr {$h / 2 + sin($i / 300.0) * $h / 3}]
    }
    return $pts
}
if {[lindex $argv 0] eq "fix"} {
    # The fix: one line item with one point for each pixel of the width.
    # A resize moves its points.
    .c create line 0 0 0 0 -fill #2563eb -tags chart
    proc redraw {} { .c coords chart [points [winfo width .c]] }
} else {
    # The bug: one item for each of the 20,000 steps, made again at each
    # resize.
    proc redraw {} {
        .c delete all
        foreach {x y} [points $::n] {
            .c create line $x $y [expr {$x + 1}] $y -fill #2563eb
        }
    }
}
bind .c <Configure> redraw
update
# Twenty steps of a resize, as a person drags the corner of the window.
for {set i 1} {$i <= 20} {incr i} {
    wm geometry . [expr {400 + $i * 10}]x[expr {240 + $i * 5}]
    update
}
puts "items [llength [.c find all]]"
