# A toy that a gamepad drives with web::gamepad::poll (ztk#310). The left
# stick or the d-pad moves the ball, A changes its color, and B puts it
# back in the middle. The page grants "web:gamepad" for this example. With
# no pad, the arrow keys move the ball.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set W 360; set H 240
canvas .c -width $W -height $H -highlightthickness 0 -background #1d1d1f
label .s -text "Connect a gamepad and press a button"
pack .c -fill both -expand 1
pack .s -fill x
set colors {#4c8dff #ff6b6b #ffd166 #06d6a0}
set ::pad [dict create x [expr {$W/2}] y [expr {$H/2}] color 0 a 0 b 0]
.c create oval 0 0 0 0 -tags ball -outline "" -fill [lindex $colors 0]

proc draw {} {
    set x [dict get $::pad x]; set y [dict get $::pad y]
    .c coords ball [expr {$x-14}] [expr {$y-14}] [expr {$x+14}] [expr {$y+14}]
    .c itemconfigure ball -fill [lindex $::colors [dict get $::pad color]]
}

# Moves the ball by dx and dy, in the canvas.
proc move {dx dy} {
    set x [expr {min(max([dict get $::pad x] + $dx, 14), $::W - 14)}]
    set y [expr {min(max([dict get $::pad y] + $dy, 14), $::H - 14)}]
    dict set ::pad x $x
    dict set ::pad y $y
}

# One state of the first pad: the axes 0 and 1, the d-pad (buttons 12 to
# 15 of the standard mapping), A (0) and B (1). A button acts when it goes
# down, not while it stays down.
proc step {pads} {
    if {![llength $pads]} return
    set p [lindex $pads 0]
    set ax [dict get $p axes]
    set bt [dict get $p pressed]
    set dx [lindex $ax 0]; set dy [lindex $ax 1]
    if {abs($dx) < 0.15} {set dx 0}
    if {abs($dy) < 0.15} {set dy 0}
    if {[lindex $bt 14] == 1} {set dx -1}
    if {[lindex $bt 15] == 1} {set dx 1}
    if {[lindex $bt 12] == 1} {set dy -1}
    if {[lindex $bt 13] == 1} {set dy 1}
    move [expr {$dx * 4}] [expr {$dy * 4}]
    set a [expr {[lindex $bt 0] == 1}]
    set b [expr {[lindex $bt 1] == 1}]
    if {$a && ![dict get $::pad a]} {dict set ::pad color [expr {([dict get $::pad color] + 1) % 4}]}
    if {$b && ![dict get $::pad b]} {dict set ::pad x [expr {$::W/2}]; dict set ::pad y [expr {$::H/2}]}
    dict set ::pad a $a
    dict set ::pad b $b
    .s configure -text [dict get $p id]
    draw
}

foreach {k dx dy} {Left -8 0 Right 8 0 Up 0 -8 Down 0 8} {
    bind . <Key-$k> [list apply {{dx dy} {move $dx $dy; draw}} $dx $dy]
}
focus .c
draw
if {[info commands web::gamepad::poll] ne ""} {
    web::gamepad::poll -interval 16 -command step
} else {
    .s configure -text "No Gamepad API here: the arrow keys move the ball"
}
