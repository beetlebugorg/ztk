# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-3-Clause
#
# Scene: 3. Edit: a video editor. A concept mock-up: it looks like an app and only
# plays a demo.

proc sceneVideo {} {
    set c [stage #202124]
    $c create rectangle 0 0 1280 44 -fill #17181a -outline ""
    $c create text 20 22 -anchor w -text "ztk Cut  -  Summer Trip.ztv" -fill #e8eaed -font {Helvetica 14 bold}
    $c create rectangle 300 60 1000 454 -fill black -outline ""
    for {set k 0} {$k < 300} {incr k 6} { $c create rectangle 300 [expr {60+$k}] 1000 [expr {66+$k}] -fill [hsv [expr {0.95 + $k/1800.0}] [expr {0.55 + $k/1200.0}] [expr {0.35 + $k/500.0}]] -outline "" -tags sky }
    $c create oval 600 260 700 360 -fill #ffd166 -outline "" -tags sun
    $c create polygon 300 454 300 380 420 330 520 370 640 310 760 360 880 320 1000 370 1000 454 -fill #1b1b3a -outline ""
    $c create polygon 300 454 300 420 450 400 600 430 780 395 1000 425 1000 454 -fill #0d0d1f -outline ""
    $c create text 990 70 -anchor ne -text "4K  60p" -fill white -font {Helvetica 11 bold}
    $c create text 650 480 -text "00:00:12:04" -fill #e8eaed -font {Courier 16 bold} -tags tc
    foreach {x1 w t} {20 260 Media 1010 250 Effects} { $c create rectangle $x1 60 [expr {$x1+$w}] 454 -fill #2b2c30 -outline ""; $c create text [expr {$x1+14}] 76 -anchor w -text $t -fill #e8eaed -font {Helvetica 12 bold} }
    for {set i 0} {$i < 6} {incr i} {
        set x [expr {32 + ($i % 2) * 120}]; set y [expr {96 + ($i / 2) * 90}]
        $c create rectangle $x $y [expr {$x+110}] [expr {$y+70}] -fill [hsv [expr {0.1 * $i + 0.5}] 0.5 0.7] -outline ""
    }
    foreach e {"Color grade" "Film grain" "Lens flare" "Speed ramp" "Glow"} y {100 140 180 220 260} { $c create text 1024 $y -anchor w -text $e -fill #c4c7cc -font {Helvetica 12} }
    $c create rectangle 0 520 1280 720 -fill #17181a -outline ""
    set tracks {{V2 #8e7cc3 {{380 200} {700 260}}} {V1 #4a90e2 {{140 300} {460 380} {860 300}}} {A1 #50c878 {{140 1000}}} {A2 #e5a50a {{300 500} {840 300}}}}
    set y 540
    foreach tr $tracks {
        lassign $tr name col clips
        $c create text 20 [expr {$y+18}] -anchor w -text $name -fill #9aa0a6 -font {Helvetica 11 bold}
        foreach cl $clips { lassign $cl x w; $c create rectangle $x $y [expr {$x+$w-4}] [expr {$y+36}] -fill $col -outline "" }
        incr y 44
    }
    for {set i 0} {$i < 120} {incr i} { $c create line [expr {140 + $i*8.3}] 640 [expr {140 + $i*8.3}] [expr {640 - 2 - 14*abs(sin($i*0.7))*abs(cos($i*0.23))}] -fill #a6e3b6 }
    $c create line 140 524 140 716 -fill #ff4d4d -width 2 -tags head
    $c create polygon 132 524 148 524 140 534 -fill #ff4d4d -tags head
    videoAnim $c 0
}
proc videoAnim {c n} {
    $c move head 3.4 0
    $c coords sun 600 [expr {260 + $n * 0.9}] 700 [expr {360 + $n * 0.9}]
    $c itemconfigure tc -text [format "00:00:%02d:%02d" [expr {12 + $n / 60}] [expr {$n % 60}]]
    later 16 [list videoAnim $c [incr n]]
}
