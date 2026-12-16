# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-3-Clause
#
# Scene: 7. Move: two phones. A concept mock-up: it looks like an app and only
# plays a demo.

proc phone {c x0 y0 bg} {
    set w 300; set h 620; set r 46
    $c create rectangle [expr {$x0-10}] [expr {$y0+$r}] [expr {$x0+$w+10}] [expr {$y0+$h-$r}] -fill #0b0b0b -outline ""
    $c create rectangle [expr {$x0+$r}] [expr {$y0-10}] [expr {$x0+$w-$r}] [expr {$y0+$h+10}] -fill #0b0b0b -outline ""
    foreach {cx cy} [list $x0 $y0 [expr {$x0+$w-2*$r}] $y0 $x0 [expr {$y0+$h-2*$r}] [expr {$x0+$w-2*$r}] [expr {$y0+$h-2*$r}]] { $c create oval [expr {$cx-10}] [expr {$cy-10}] [expr {$cx+2*$r+10}] [expr {$cy+2*$r+10}] -fill #0b0b0b -outline "" }
    $c create rectangle $x0 [expr {$y0+$r}] [expr {$x0+$w}] [expr {$y0+$h-$r}] -fill $bg -outline ""
    $c create rectangle [expr {$x0+$r}] $y0 [expr {$x0+$w-$r}] [expr {$y0+$h}] -fill $bg -outline ""
    foreach {cx cy} [list $x0 $y0 [expr {$x0+$w-2*$r}] $y0 $x0 [expr {$y0+$h-2*$r}] [expr {$x0+$w-2*$r}] [expr {$y0+$h-2*$r}]] { $c create oval $cx $cy [expr {$cx+2*$r}] [expr {$cy+2*$r}] -fill $bg -outline "" }
    $c create rectangle [expr {$x0+110}] [expr {$y0+12}] [expr {$x0+190}] [expr {$y0+36}] -fill black -outline ""
    $c create text [expr {$x0+40}] [expr {$y0+24}] -text "9:41" -fill white -font {Helvetica 11 bold}
}
proc sceneMobile {} {
    set c [stage #f2f2f7]
    for {set k 0} {$k < 720} {incr k 8} { $c create rectangle 0 $k 1280 [expr {$k+8}] -fill [hsv [expr {0.75 + $k/3000.0}] 0.35 [expr {1.0 - $k/2400.0}]] -outline "" }
    phone $c 260 50 #000000
    $c create text 290 120 -anchor w -text "Activity" -fill white -font {Helvetica 22 bold}
    foreach r {110 84 58} col {#fa114f #92e82a #1eeaef} dim {#3a0614 #253a0a #073a3b} i {0 1 2} {
        $c create oval [expr {410-$r}] [expr {300-$r}] [expr {410+$r}] [expr {300+$r}] -outline $dim -width 22
        $c create arc [expr {410-$r}] [expr {300-$r}] [expr {410+$r}] [expr {300+$r}] -start 90 -extent 0 -style arc -outline $col -width 22 -tags ring$i
    }
    foreach {t v col y} {Move "0 cal" #fa114f 460 Exercise "0 min" #92e82a 510 Stand "0 hr" #1eeaef 560} {
        $c create text 290 $y -anchor w -text $t -fill white -font {Helvetica 14 bold}
        $c create text 530 $y -anchor e -text $v -fill $col -font {Helvetica 16 bold} -tags val$t
    }
    phone $c 720 50 #2f6fd6
    for {set k 0} {$k < 620} {incr k 10} { $c create rectangle 720 [expr {96+$k}] 1020 [expr {106+$k}] -fill [hsv [expr {0.58 + $k/5000.0}] 0.6 [expr {0.92 - $k/1600.0}]] -outline "" }
    $c create text 870 150 -text "Cupertino" -fill white -font {Helvetica 22}
    $c create text 870 225 -text "21\u00b0" -fill white -font {Helvetica 72} -tags temp
    $c create text 870 290 -text "Clear  H:24\u00b0 L:12\u00b0" -fill white -font {Helvetica 13 bold}
    $c create oval 820 330 920 430 -fill #ffd166 -outline "" -tags wsun
    for {set i 0} {$i < 6} {incr i} {
        set x [expr {745 + $i * 46}]
        $c create text $x 480 -text [expr {$i ? "[expr {$i+9}]" : "Now"}] -fill white -font {Helvetica 11 bold}
        $c create text $x 540 -text "[expr {21 + $i % 3}]\u00b0" -fill white -font {Helvetica 13 bold}
    }
    mobileAnim $c 0
}
proc mobileAnim {c n} {
    set t [expr {min(1.0, $n / 70.0)}]
    set e [expr {1 - pow(1 - $t, 3)}]
    foreach i {0 1 2} goal {-300 -250 -330} { $c itemconfigure ring$i -extent [expr {$goal * $e}] }
    $c itemconfigure valMove -text "[expr {int(640 * $e)}] cal"
    $c itemconfigure valExercise -text "[expr {int(42 * $e)}] min"
    $c itemconfigure valStand -text "[expr {int(11 * $e)}] hr"
    set s [expr {8 * sin($n * 0.08)}]
    $c coords wsun [expr {820-$s}] [expr {330-$s}] [expr {920+$s}] [expr {430+$s}]
    later 16 [list mobileAnim $c [incr n]]
}
