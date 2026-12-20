# The scene of the picture compare of the canvas (tests/canvas-pixels.sh):
# the item types and the line styles of the canvas on one canvas. The
# script paints the canvas into a photo with `PATHNAME image` of Tk 9.1
# and writes it to the PNG file of argv.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
canvas .c -width 480 -height 320 -background white -highlightthickness 0 -borderwidth 0
pack .c
set y 20
foreach cap {butt projecting round} {
    .c create line 20 $y 120 $y -width 10 -capstyle $cap
    incr y 30
}
set x 150
foreach join {bevel miter round} {
    .c create line $x 80 [expr {$x + 30}] 20 [expr {$x + 60}] 80 -width 10 -joinstyle $join
    incr x 80
}
set y 110
foreach arrow {first last both} {
    .c create line 20 $y 120 $y -width 2 -arrow $arrow
    incr y 25
}
set y 110
foreach dash {. - -. {6 4}} {
    .c create line 150 $y 300 $y -width 2 -dash $dash
    incr y 20
}
.c create rectangle 330 20 400 70 -fill #4a90d9 -outline black -width 2
.c create oval 410 20 470 70 -fill #d94a4a -outline black -width 2
.c create polygon 330 90 400 90 365 140 -fill #4ad94a -outline black -width 2
set x 20
foreach style {pieslice chord arc} {
    .c create arc $x 200 [expr {$x + 80}] 280 -start 30 -extent 240 -style $style -fill #d9b04a -outline black -width 2
    incr x 100
}
.c create line 330 180 360 230 400 180 440 230 -width 2 -smooth true
.c create line 330 240 360 290 400 240 440 290 -width 2
update
image create photo shot
.c image shot
shot write [lindex $argv 0] -format png
exit
