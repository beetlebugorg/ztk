# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-3-Clause
#
# Scene: 2. Create: a studio for beats. A concept mock-up: it looks like an app and only
# plays a demo.

proc sceneStudio {} {
    set c [stage #1d1f27]
    $c create rectangle 0 0 1280 56 -fill #15161c -outline ""
    $c create text 24 28 -anchor w -text "ztk Studio" -fill #f5f5f5 -font {Helvetica 18 bold}
    $c create text 640 28 -text "120 BPM   4/4   Am" -fill #9aa0b4 -font {Courier 16 bold}
    $c create oval 1180 14 1208 42 -fill #ff4d6d -outline ""
    set rows {Kick Snare "Hi-hat" Bass Lead Pad}
    set pat {
        {1 0 0 0 1 0 0 0 1 0 0 0 1 0 0 0}
        {0 0 0 0 1 0 0 0 0 0 0 0 1 0 0 0}
        {1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1}
        {1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 1}
        {1 0 0 1 0 0 1 0 1 0 0 1 0 1 0 0}
        {1 0 0 0 0 0 0 0 1 0 0 0 0 0 0 0}
    }
    set cols {#ff6b6b #feca57 #48dbfb #1dd1a1 #a29bfe #ff9ff3}
    for {set r 0} {$r < 6} {incr r} {
        set y [expr {90 + $r * 58}]
        $c create rectangle 20 $y 170 [expr {$y+48}] -fill #2a2d38 -outline ""
        $c create text 36 [expr {$y+24}] -anchor w -text [lindex $rows $r] -fill white -font {Helvetica 14 bold}
        for {set s 0} {$s < 16} {incr s} {
            set x [expr {190 + $s * 66 + ($s / 4) * 8}]
            set on [lindex $pat $r $s]
            $c create rectangle $x $y [expr {$x+58}] [expr {$y+48}] -fill [expr {$on ? [lindex $cols $r] : "#2f3240"}] -outline "" -tags [list cell col$s [expr {$on ? "on" : "off"}]]
        }
    }
    $c create rectangle 0 0 0 0 -outline white -width 3 -tags head
    # Mixer faders and meters.
    for {set i 0} {$i < 8} {incr i} {
        set x [expr {190 + $i * 132}]
        $c create rectangle $x 470 [expr {$x+110}] 700 -fill #24262f -outline ""
        $c create text [expr {$x+55}] 685 -text "CH [expr {$i+1}]" -fill #9aa0b4 -font {Helvetica 10 bold}
        $c create rectangle [expr {$x+20}] 490 [expr {$x+34}] 670 -fill #15161c -outline ""
        $c create rectangle [expr {$x+20}] 670 [expr {$x+34}] 670 -fill #1dd1a1 -outline "" -tags meter$i
        $c create rectangle [expr {$x+60}] 560 [expr {$x+92}] 576 -fill #d0d3dc -outline "" -tags fader$i
    }
    $c create text 30 500 -anchor w -text "Mixer" -fill white -font {Helvetica 16 bold}
    studioAnim $c 0
}
proc studioAnim {c n} {
    set s [expr {$n % 16}]
    set x [expr {190 + $s * 66 + ($s / 4) * 8}]
    $c coords head [expr {$x-3}] 87 [expr {$x+61}] 431
    $c itemconfigure off -fill #2f3240
    $c itemconfigure "col$s&&off" -fill #454a5e
    for {set i 0} {$i < 8} {incr i} {
        set x0 [expr {190 + $i * 132}]
        set lv [expr {abs(sin($n * 0.9 + $i * 1.3)) * (0.5 + 0.5 * ($s % 4 == 0))}]
        $c coords meter$i [expr {$x0+20}] [expr {670 - 170 * $lv}] [expr {$x0+34}] 670
        $c itemconfigure meter$i -fill [expr {$lv > 0.8 ? "#ff6b6b" : ($lv > 0.55 ? "#feca57" : "#1dd1a1")}]
        set fy [expr {540 + 60 * sin($i + $n * 0.05)}]
        $c coords fader$i [expr {$x0+60}] $fy [expr {$x0+92}] [expr {$fy+16}]
    }
    later 125 [list studioAnim $c [incr n]]
}
