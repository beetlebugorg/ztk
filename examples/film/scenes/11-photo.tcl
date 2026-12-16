# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-3-Clause
#
# Scene: 10. Shine: a photo editor. A concept mock-up: it looks like an app and only
# plays a demo.

proc scenePhoto {} {
    set c [stage #1a1a1a]
    $c create text 24 30 -anchor w -text "ztk Photo  -  Lake.raw" -fill #ddd -font {Helvetica 14 bold}
    set ::px {}
    for {set y 0} {$y < 40} {incr y} {
        for {set x 0} {$x < 60} {incr x} {
            set h [expr {$y < 18 ? 0.58 + $y * 0.01 : ($y < 24 ? 0.3 : 0.55)}]
            set v [expr {$y < 18 ? 0.95 - $y * 0.02 : ($y < 24 ? 0.35 + 0.1 * sin($x * 0.5) : 0.6 - ($y - 24) * 0.015)}]
            if {$y < 24 && $y >= 18 && ($x * 3 + $y * 7) % 11 < 4} { set v 0.25 }
            set id [$c create rectangle [expr {60 + $x * 14}] [expr {60 + $y * 14}] [expr {74 + $x * 14}] [expr {74 + $y * 14}] -outline "" -fill [hsv $h 0.6 $v]]
            lappend ::px $id $h $v
        }
    }
    $c create rectangle 940 60 1250 660 -fill #242424 -outline ""
    foreach t {Exposure Contrast Warmth Saturation Vignette} y {110 190 270 350 430} {
        $c create text 960 $y -anchor w -text $t -fill #ccc -font {Helvetica 12 bold}
        $c create line 960 [expr {$y+28}] 1230 [expr {$y+28}] -fill #555 -width 4
        $c create oval 1088 [expr {$y+20}] 1104 [expr {$y+36}] -fill white -outline "" -tags knob$t
    }
    photoAnim $c 0
}
proc photoAnim {c n} {
    set warm [expr {0.08 * sin($n * 0.05)}]
    set sat [expr {0.6 + 0.35 * sin($n * 0.04 + 1)}]
    set exp [expr {1.0 + 0.25 * sin($n * 0.03)}]
    if {$n % 3 == 0} {
        foreach {id h v} $::px { $c itemconfigure $id -fill [hsv [expr {$h - $warm}] $sat [expr {min(1.0, $v * $exp)}]] }
    }
    foreach t {Exposure Contrast Warmth Saturation Vignette} k {0.03 0.02 0.05 0.04 0.025} y {110 190 270 350 430} {
        set x [expr {1096 + 110 * sin($n * $k + $y)}]
        $c coords knob$t [expr {$x-8}] [expr {$y+20}] [expr {$x+8}] [expr {$y+36}]
    }
    later 33 [list photoAnim $c [incr n]]
}
