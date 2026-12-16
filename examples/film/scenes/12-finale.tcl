# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 11. Imagine: 3,000 items. A concept mock-up: it looks like an app and only
# plays a demo.

proc sceneFinale {} {
    set c [stage #05060a]
    set ::nitems 0
    for {set g 0} {$g < 60} {incr g} {
        set cx [expr {80 + ($g % 10) * 124}]
        set cy [expr {80 + ($g / 10) * 112}]
        for {set k 0} {$k < 50} {incr k} {
            set ring [expr {$k % 5}]
            set a [expr {$k * 6.2832 / 50.0 * 3}]
            set r [expr {6 + $ring * 8}]
            set x [expr {$cx + $r * cos($a)}]; set y [expr {$cy + $r * sin($a)}]
            set col [hsv [expr {$g / 60.0 + $k / 150.0}] 0.75 1.0]
            set z [expr {4.5 - $ring * 0.6}]
            if {$k % 2} {
                $c create oval [expr {$x-$z}] [expr {$y-$z}] [expr {$x+$z}] [expr {$y+$z}] -fill $col -outline "" -tags g$g
            } else {
                $c create oval [expr {$x-$z}] [expr {$y-$z}] [expr {$x+$z}] [expr {$y+$z}] -outline $col -width 1.5 -tags g$g
            }
            incr ::nitems
        }
        set ::ph($g) [expr {$g * 0.37}]
    }
    $c create text 640 640 -text "$::nitems items, live" -fill #ffffff -font {Helvetica 20 bold} -tags label
    finaleAnim $c 0
}
proc finaleAnim {c n} {
    for {set g 0} {$g < 60} {incr g} {
        set t [expr {$n * 0.06 + $::ph($g)}]
        $c move g$g [expr {2.4 * cos($t)}] [expr {1.8 * sin(1.3 * $t)}]
    }
    later 16 [list finaleAnim $c [incr n]]
}
proc sceneEnd {} {
    if {[winfo exists .c]} {
        .c delete label
        .c create rectangle 0 250 1280 470 -fill #05060a -outline "" -stipple ""
        .c create text 640 330 -text "ztk" -fill white -font {Helvetica 110 bold}
        .c create text 640 430 -text "Imagine what you could build." -fill #d0d4e0 -font {Helvetica 26}
        .c create text 640 690 -text "All apps shown are concept mock-ups made to explore ztk. Names and data are fictional." -fill #8a8fa0 -font {Helvetica 12}
    }
}
