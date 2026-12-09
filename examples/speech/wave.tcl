# SPDX-License-Identifier: BSD-2-Clause
#! The live picture of the voice: a row of bars on a canvas that move
#! with the level of the sound, drawn at 60 frames a second.
#!
#! Each bar is one canvas line with round caps, 3 px wide, 6 px apart,
#! on whole pixels, so the edges stay crisp at each scale. The newest
#! level comes in at the right. A new bar comes each 40 ms (two blocks of
#! audio, the higher level of the two), and between two bars the row
#! slides left by the time since the last one, so the motion is smooth at
#! 60 fps and not in steps of 40 ms. The height of each bar moves toward
#! its level by half of the distance in each frame, so a bar grows in
#! one or two frames and does not jump. The bars are mirrored about the
#! middle line, as the wave of a voice memo.
#!
#! The bars have one color: the accent of Ember while the app listens,
#! and a quiet line color when it does not. With no listening the bars
#! go down to dots, and the timer stops when they are still, so an idle
#! window draws nothing.
#!
#! wave::create W makes the canvas. wave::push W LEVEL adds a level from 0
#! to 1. wave::live W ON turns the listening color on or off.
#! wave::frames W gives the count of frames drawn (for the tests).

namespace eval wave {
    variable step 6        ;# px from one bar to the next
    variable width 3       ;# px of a bar
    variable period 40     ;# ms of audio in one bar
    variable frame 16      ;# ms of one frame: 60 fps
    # Per canvas: the levels, the heights on screen, the time of the last
    # bar, the state, the timer, and the frame count.
    variable levels
    variable heights
    variable last
    variable on
    variable job
    variable count
    variable pending
}

proc wave::create {w} {
    variable levels
    variable heights
    variable last
    variable on
    variable job
    variable count
    variable pending
    canvas $w -height 96 -highlightthickness 0 -borderwidth 0
    ztk::class $w add wave
    set levels($w) {}
    set heights($w) {}
    set last($w) [clock milliseconds]
    set on($w) 0
    set job($w) ""
    set count($w) 0
    set pending($w) -1
    bind $w <Configure> [list [namespace current]::layout $w]
    bind $w <Destroy> [list after cancel [list [namespace current]::draw $w]]
    return $w
}

# One bar for each step of the width, as dots.
proc wave::layout {w} {
    variable step
    variable width
    variable levels
    variable heights
    set n [expr {max(1, ([winfo width $w] - 2 * $step) / $step + 1)}]
    set old $levels($w)
    set have [llength $old]
    if {$have < $n} {
        set levels($w) [concat [lrepeat [expr {$n - $have}] 0.0] $old]
        set heights($w) [concat [lrepeat [expr {$n - $have}] 0.0] $heights($w)]
    } else {
        set levels($w) [lrange $old end-[expr {$n - 1}] end]
        set heights($w) [lrange $heights($w) end-[expr {$n - 1}] end]
    }
    $w delete bar
    for {set i 0} {$i < $n} {incr i} {
        $w create line 0 0 0 0 -width $width -capstyle round -tags [list bar b$i]
    }
    colors $w
    wake $w
}

proc wave::colors {w} {
    variable on
    if {![winfo exists $w]} return
    set dark [expr {[ztk::style scheme] eq "dark"}]
    if {$on($w)} {
        set c [expr {$dark ? "#f2a36c" : "#a3360e"}]
    } else {
        set c [expr {$dark ? "#3c3d42" : "#c4c1b9"}]
    }
    $w itemconfigure bar -fill $c
}

proc wave::live {w state} {
    variable on
    set on($w) [expr {!!$state}]
    colors $w
    wake $w
}

# Adds a level. Two blocks of audio make one bar: the higher level.
proc wave::push {w level} {
    variable levels
    variable last
    variable pending
    if {$pending($w) < 0} {
        set pending($w) $level
        return
    }
    set level [expr {max($level, $pending($w))}]
    set pending($w) -1
    set levels($w) [lrange [lappend levels($w) $level] 1 end]
    set last($w) [clock milliseconds]
    wake $w
}

proc wave::frames {w} {
    variable count
    return $count($w)
}

proc wave::wake {w} {
    variable job
    if {$job($w) eq ""} { set job($w) [after idle [list [namespace current]::draw $w]] }
}

proc wave::draw {w} {
    variable step
    variable period
    variable frame
    variable levels
    variable heights
    variable last
    variable on
    variable job
    variable count
    set job($w) ""
    if {![winfo exists $w]} return
    set t [clock milliseconds]
    set h [winfo height $w]
    set mid [expr {$h / 2}]
    set max [expr {$h - 16}]
    # The slide since the last bar, while the audio comes in.
    set slide 0
    if {$on($w)} {
        set slide [expr {int(min(1.0, ($t - $last($w)) / double($period)) * $step)}]
    }
    set n [llength $levels($w)]
    set x0 [expr {[winfo width $w] - $step - ($n - 1) * $step - $slide}]
    set moving [expr {$on($w)}]
    set out {}
    set i 0
    foreach lv $levels($w) ht $heights($w) {
        set target [expr {$on($w) ? $lv * $max : 0.0}]
        set ht [expr {$ht + ($target - $ht) * 0.5}]
        if {abs($target - $ht) < 0.5} { set ht $target } else { set moving 1 }
        lappend out $ht
        # A whole number of pixels, at least a dot.
        set half [expr {max(1, int(round($ht / 2.0)))}]
        set x [expr {$x0 + $i * $step}]
        $w coords b$i $x [expr {$mid - $half}] $x [expr {$mid + $half}]
        incr i
    }
    set heights($w) $out
    incr count($w)
    if {$moving && [winfo ismapped $w]} {
        set spent [expr {[clock milliseconds] - $t}]
        set job($w) [after [expr {max(1, $frame - $spent)}] [list [namespace current]::draw $w]]
    }
}
