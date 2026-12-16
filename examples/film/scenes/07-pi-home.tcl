# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: Home: a custom app for your life, your home, on a 7-inch
# touchscreen wired to a Raspberry Pi board. A concept mock-up: it looks
# like an app and only plays a demo.

proc piCard {c x0 y0 x1 y1 args} {
    shadow $c $x0 $y0 $x1 $y1 14 #f3f0eb 6
    rrect $c $x0 $y0 $x1 $y1 14 -fill white -outline "" {*}$args
}
proc piEase {p} { expr {$p <= 0 ? 0.0 : $p >= 1 ? 1.0 : 1 - pow(1 - $p, 3)} }
proc piClamp {v} { expr {max(0.0, min(1.0, $v))} }

# The board: PCB, header, chips, ports, and the display ribbon.
proc piBoard {c} {
    set x0 300; set y0 580; set x1 980; set y1 722
    rrect $c [expr {$x0+8}] [expr {$y0+10}] [expr {$x1+8}] [expr {$y1+10}] 16 -fill #0b0806 -outline ""
    rrect $c $x0 $y0 $x1 $y1 16 -fill #1b6a39 -outline #124d28 -width 2
    # Copper traces under the solder mask.
    for {set i 0} {$i < 14} {incr i} {
        set y [expr {$y0 + 52 + $i * 5}]
        set xa [expr {$x0 + 60 + $i * 9}]
        $c create line $xa $y [expr {$xa+90}] $y [expr {$xa+110}] [expr {$y+20}] [expr {$xa+260}] [expr {$y+20}] -fill #23803f -width 1
    }
    for {set i 0} {$i < 8} {incr i} {
        set x [expr {$x0 + 640 - $i * 6}]
        $c create line $x [expr {$y0+50}] $x [expr {$y0+70}] [expr {$x-30}] [expr {$y0+100}] -fill #23803f -width 1
    }
    # Mounting holes with gold rings.
    foreach {hx hy} [list [expr {$x0+20}] [expr {$y0+20}] [expr {$x1-20}] [expr {$y0+20}] [expr {$x0+20}] [expr {$y1-34}] [expr {$x1-20}] [expr {$y1-34}]] {
        $c create oval [expr {$hx-10}] [expr {$hy-10}] [expr {$hx+10}] [expr {$hy+10}] -fill #d6b25a -outline ""
        $c create oval [expr {$hx-5}] [expr {$hy-5}] [expr {$hx+5}] [expr {$hy+5}] -fill #15110e -outline ""
    }
    # The 40-pin GPIO header, two rows of twenty.
    $c create rectangle 356 588 802 630 -fill #121212 -outline #2a2a2a
    for {set i 0} {$i < 20} {incr i} {
        foreach row {0 1} {
            set k [expr {$i*2+$row}]
            set x [expr {368 + $i * 22}]; set y [expr {599 + $row * 20}]
            $c create oval [expr {$x-10}] [expr {$y-10}] [expr {$x+10}] [expr {$y+10}] -fill #7a5a10 -outline "" -state hidden -tags ph$k
            $c create rectangle [expr {$x-4}] [expr {$y-4}] [expr {$x+4}] [expr {$y+4}] -fill #c9a227 -outline #8a6d16 -tags pin$k
        }
    }
    $c create text 352 640 -anchor nw -text "J8  GPIO" -fill #e8f5e9 -font {Helvetica 8 bold}
    # SoC under a metal lid, RAM, and the I/O chip.
    rrect $c 470 652 548 712 4 -fill #b9bec3 -outline #8d9297
    $c create rectangle 476 658 542 706 -fill "" -outline #d6dadd
    $c create text 509 682 -text "ZK2712\nC1  2.4G" -fill #5b6064 -font {Helvetica 7 bold} -justify center
    $c create rectangle 566 656 626 704 -fill #1a1a1a -outline #333
    $c create text 596 680 -text "8GB\nLPDDR4X" -fill #8a8a8a -font {Helvetica 7} -justify center
    $c create rectangle 652 664 690 694 -fill #1a1a1a -outline #333
    $c create text 671 679 -text "IO1" -fill #8a8a8a -font {Helvetica 7}
    foreach {x y} {700 652 712 652 724 652 700 700 712 700 452 690 452 700 640 708} { $c create rectangle $x $y [expr {$x+6}] [expr {$y+3}] -fill #b08a4a -outline "" }
    # Two USB 3, two USB 2, and Ethernet on the right edge.
    foreach {y col} {600 #1f5fd1 636 #1a1a1a} {
        $c create rectangle 908 $y 994 [expr {$y+30}] -fill #c8ccd1 -outline #8e9399
        $c create rectangle 916 [expr {$y+8}] 990 [expr {$y+22}] -fill $col -outline ""
    }
    $c create rectangle 904 672 994 722 -fill #c8ccd1 -outline #8e9399
    $c create rectangle 916 680 988 716 -fill #1a1a1a -outline ""
    $c create rectangle 918 682 930 688 -fill #1d5c1d -outline "" -tags ethA
    $c create rectangle 974 682 986 688 -fill #6a4a0a -outline "" -tags ethL
    # Power and activity LEDs, and the silkscreen.
    $c create rectangle 326 652 336 660 -fill #5a1010 -outline "" -tags pwr
    $c create rectangle 326 668 336 676 -fill #0c3a10 -outline "" -tags act
    $c create text 342 656 -anchor w -text "PWR" -fill #e8f5e9 -font {Helvetica 7}
    $c create text 342 672 -anchor w -text "ACT" -fill #e8f5e9 -font {Helvetica 7}
    $c create text 330 700 -anchor w -text "Raspberry Pi 5" -fill #eef7ef -font {Helvetica 13 bold}
    $c create text 760 712 -anchor w -text "© 2026  Model B" -fill #cfe6d3 -font {Helvetica 7}
    # The display connector and its ribbon.
    $c create rectangle 820 640 880 656 -fill #e9dfc6 -outline #a89a76
    $c create rectangle 820 656 880 662 -fill #2a2a2a -outline ""
    $c create polygon 612 540 668 540 680 590 880 642 820 642 640 600 -fill #d6c49a -outline #ad9b6f -smooth 1
    for {set i 1} {$i < 6} {incr i} {
        set a [expr {612 + $i * 9.3}]; set b [expr {820 + $i * 10}]
        $c create line $a 541 [expr {$a + 18}] 594 $b 641 -fill #c2ae80 -smooth 1
    }
}

proc piRoomCard {c i x y name lit} {
    set w 179; set h 110
    piCard $c $x $y [expr {$x+$w}] [expr {$y+$h}] -tags cd$i
    $c create oval [expr {$x+16}] [expr {$y+16}] [expr {$x+54}] [expr {$y+54}] -fill #e7e2da -outline "" -tags bulb$i
    # A small bulb glyph.
    $c create oval [expr {$x+27}] [expr {$y+23}] [expr {$x+43}] [expr {$y+39}] -fill #a39b90 -outline "" -tags bs$i
    $c create rectangle [expr {$x+31}] [expr {$y+38}] [expr {$x+39}] [expr {$y+46}] -fill #a39b90 -outline "" -tags bs$i
    rrect $c [expr {$x+$w-58}] [expr {$y+22}] [expr {$x+$w-14}] [expr {$y+48}] 13 -fill #d9d3ca -outline "" -tags sw$i
    $c create oval [expr {$x+$w-56}] [expr {$y+24}] [expr {$x+$w-34}] [expr {$y+46}] -fill white -outline "" -tags kn$i
    $c create text [expr {$x+16}] [expr {$y+74}] -anchor w -text $name -fill #1d1d1f -font {Helvetica 13 bold}
    $c create text [expr {$x+16}] [expr {$y+94}] -anchor w -text "Off" -fill #8a847c -font {Helvetica 10} -tags st$i
    lappend ::piCards [list $x $y $w $lit]
}

proc piIcon {c kind x y {s 1.0} {tag ""}} {
    switch $kind {
        sun {
            $c create oval [expr {$x-7*$s}] [expr {$y-7*$s}] [expr {$x+7*$s}] [expr {$y+7*$s}] -fill #ffb020 -outline "" -tags $tag
        }
        cloud {
            $c create oval [expr {$x-9*$s}] [expr {$y-2*$s}] [expr {$x+1*$s}] [expr {$y+7*$s}] -fill #b8c2cc -outline ""
            $c create oval [expr {$x-4*$s}] [expr {$y-7*$s}] [expr {$x+7*$s}] [expr {$y+5*$s}] -fill #b8c2cc -outline ""
            $c create rectangle [expr {$x-5*$s}] [expr {$y+2*$s}] [expr {$x+8*$s}] [expr {$y+7*$s}] -fill #b8c2cc -outline ""
        }
        rain {
            piIcon $c cloud $x [expr {$y-3*$s}] $s
            foreach d {-5 0 5} { $c create line [expr {$x+$d*$s}] [expr {$y+6*$s}] [expr {$x+($d-2)*$s}] [expr {$y+11*$s}] -fill #4a90e2 -width 2 }
        }
    }
}

proc scenePi {} {
    set c [stage #15110e]
    set ::piT0 [clock milliseconds]
    set ::piCards {}
    # A warm desk with a pool of lamp light.
    vgrad $c 0 0 1280 720 #2b221c #0f0c0a 8
    foreach r {620 520 420} v {0.04 0.07 0.10} { $c create oval [expr {640-$r}] [expr {300-$r*0.6}] [expr {640+$r}] [expr {300+$r*0.6}] -fill [mix #1f1915 #5a4330 $v] -outline "" }
    piBoard $c
    # The 7-inch display in its bezel.
    rrect $c 206 10 1074 560 22 -fill #050505 -outline ""
    rrect $c 212 14 1068 554 20 -fill #111113 -outline #2d2d31 -width 2
    $c create line 232 18 1048 18 -fill #3a3a3f
    $c create oval 636 540 644 548 -fill #1c1c1f -outline ""
    $c create rectangle 236 34 1044 530 -fill #f3f0eb -outline ""
    # Top bar: app, date, weather, Wi-Fi, clock.
    $c create oval 252 44 284 76 -fill #ff7a45 -outline ""
    icon $c home 268 61 white 0.9
    $c create text 294 52 -anchor w -text "Hearth" -fill #1d1d1f -font {Helvetica 16 bold}
    $c create text 294 70 -anchor w -text "Good evening, Sam  ·  Tuesday, 16 December" -fill #8a847c -font {Helvetica 9}
    piIcon $c sun 846 60 0.9
    $c create text 858 60 -anchor w -text "12°" -fill #1d1d1f -font {Helvetica 12 bold}
    foreach r {12 8 4} { $c create arc [expr {916-$r}] [expr {66-$r}] [expr {916+$r}] [expr {66+$r}] -start 45 -extent 90 -style arc -outline #1d1d1f -width 2 }
    $c create oval 914 64 918 68 -fill #1d1d1f -outline ""
    $c create text 1028 60 -anchor e -text "19:42" -fill #1d1d1f -font {Helvetica 24 bold} -tags clock
    # Rooms.
    set i 0
    foreach {name x y lit} {"Living room" 252 92 "4 lights · 80%" "Kitchen" 443 92 "3 lights · 100%" "Bedroom" 252 212 "2 lights · 40%" "Garden" 443 212 "Path lights · 60%"} {
        piRoomCard $c $i $x $y $name $lit
        incr i
    }
    # Scenes.
    set x 252
    foreach s {Morning Away "Movie night" Evening} w {84 70 110 82} i {0 1 2 3} {
        rrect $c $x 334 [expr {$x+$w}] 370 18 -fill white -outline #e4ded5 -tags sc$i
        $c create text [expr {$x+$w/2}] 352 -text $s -fill #3a3631 -font {Helvetica 11 bold} -tags sct$i
        if {$i == 3} { set ::piEvening [list [expr {$x+$w/2}] 352] }
        incr x [expr {$w + 12}]
    }
    # Energy today.
    piCard $c 252 384 622 514
    $c create text 268 402 -anchor w -text "Energy today" -fill #1d1d1f -font {Helvetica 12 bold}
    $c create text 606 402 -anchor e -text "0.0 kWh" -fill #ff7a45 -font {Helvetica 13 bold} -tags kwh
    $c create text 606 418 -anchor e -text "Solar 62%  ·  − 18% vs last week" -fill #8a847c -font {Helvetica 8}
    foreach y {440 462 484} { $c create line 268 $y 606 $y -fill #efebe5 }
    $c create line 268 504 606 504 -fill #ddd7ce
    foreach h {0 6 12 18 24} { $c create text [expr {268 + $h * 338 / 24.0}] 510 -text [format %02d $h] -fill #a8a199 -font {Helvetica 7} -anchor n }
    set ::piEnergy {}
    for {set k 0} {$k <= 40} {incr k} {
        set hr [expr {$k * 19.7 / 40}]
        set v [expr {0.18 + 0.45 * exp(-pow(($hr-7.5)/1.4, 2)) + 0.25 * exp(-pow(($hr-13)/2.5, 2)) + 0.75 * exp(-pow(($hr-19)/1.6, 2)) + 0.03 * sin($k * 1.7)}]
        lappend ::piEnergy [expr {268 + $hr * 338 / 24.0}] [expr {502 - $v * 58}]
    }
    $c create polygon 268 504 268 504 268 504 -fill #ffe6d4 -outline "" -tags earea
    $c create line 268 504 268 504 -fill #ff7a45 -width 2.5 -smooth 1 -tags eline
    $c create oval 0 0 0 0 -fill #ff7a45 -outline white -width 2 -tags edot
    # Climate dial.
    piCard $c 634 92 842 322
    $c create text 650 110 -anchor w -text "Climate" -fill #1d1d1f -font {Helvetica 12 bold}
    $c create text 826 110 -anchor e -text "Living room" -fill #8a847c -font {Helvetica 9}
    for {set k 0} {$k <= 30} {incr k} {
        set a [expr {(225 - $k * 9) * acos(-1) / 180}]
        $c create line [expr {738 + 82*cos($a)}] [expr {212 - 82*sin($a)}] [expr {738 + 88*cos($a)}] [expr {212 - 88*sin($a)}] -fill [expr {$k % 5 ? "#e4ded5" : "#bdb5aa"}]
    }
    $c create arc 666 140 810 284 -start 225 -extent -270 -style arc -outline #eee8e0 -width 12
    $c create arc 666 140 810 284 -start 225 -extent -1 -style arc -outline #ff7a45 -width 12 -tags dial
    $c create oval 0 0 0 0 -fill white -outline #ff7a45 -width 3 -tags dknob
    $c create text 738 204 -text "19.0°" -fill #1d1d1f -font {Helvetica 28 bold} -tags temp
    $c create text 738 234 -text "Heating to 21.5°" -fill #ff7a45 -font {Helvetica 9 bold}
    foreach x {690 786} t {"−" "+"} { $c create oval [expr {$x-15}] 284 [expr {$x+15}] 314 -fill #f3f0eb -outline ""; $c create text $x 298 -text $t -fill #3a3631 -font {Helvetica 14 bold} }
    $c create text 738 299 -text "Humidity 46%" -fill #8a847c -font {Helvetica 8}
    # Weather.
    piCard $c 854 92 1028 322
    $c create text 870 110 -anchor w -text "Maple Harbor" -fill #1d1d1f -font {Helvetica 11 bold}
    for {set k 0} {$k < 8} {incr k} { $c create line 0 0 0 0 -fill #ffb020 -width 2 -capstyle round -tags wray$k }
    $c create oval 879 141 905 167 -fill #ffb020 -outline ""
    $c create text 1012 154 -anchor e -text "12°" -fill #1d1d1f -font {Helvetica 26 bold}
    $c create text 870 188 -anchor w -text "Clear evening  ·  H 14° L 6°" -fill #8a847c -font {Helvetica 8}
    $c create line 870 202 1012 202 -fill #efebe5
    foreach d {Wed Thu Fri Sat} k {sun cloud rain cloud} hi {14 11 9 10} lo {6 5 4 3} y {222 248 274 300} {
        $c create text 870 $y -anchor w -text $d -fill #3a3631 -font {Helvetica 10 bold}
        piIcon $c $k 918 $y 0.8
        $c create text 1012 $y -anchor e -text "$hi°  $lo°" -fill #3a3631 -font {Helvetica 10}
    }
    # Front door camera.
    rrect $c 634 334 1028 514 14 -fill #0e1720 -outline ""
    vgrad $c 640 340 1022 444 #1c2c40 #0f1a24 6
    $c create oval 760 360 1000 470 -fill #13202c -outline "" -tags camglow
    $c create polygon 640 450 760 432 900 440 1022 428 1022 508 640 508 -fill #121c16 -outline ""
    for {set x 650} {$x < 1022} {incr x 18} { $c create rectangle $x 416 [expr {$x+8}] 458 -fill #1c2520 -outline "" }
    $c create rectangle 640 424 1022 430 -fill #1c2520 -outline ""
    $c create polygon 700 360 676 420 724 420 -fill #0a120d -outline ""
    $c create polygon 700 380 668 444 732 444 -fill #0a120d -outline ""
    $c create oval 946 392 960 406 -fill #3a3220 -outline "" -tags porch
    $c create polygon 0 0 14 -8 30 -8 38 -14 40 -4 34 4 6 4 -fill #05080a -outline "" -smooth 1 -tags cat
    $c move cat 650 476
    set ::piCatX 650
    $c create oval 650 348 660 358 -fill #ff3b30 -outline "" -tags live
    $c create text 666 353 -anchor w -text "LIVE  ·  Front door" -fill white -font {Helvetica 9 bold}
    $c create text 1016 500 -anchor e -text "19:42:07" -fill #c8d0d8 -font {Courier 9} -tags camts
    # Touch ripple and the scene toast.
    $c create oval 0 0 0 0 -outline "" -width 3 -tags tap
    rrect $c 540 -46 740 -10 18 -fill #1d1d1f -outline "" -tags toast
    $c create text 640 -28 -text "Evening scene on  ·  4 rooms" -fill white -font {Helvetica 10 bold} -tags toast
    set ::piToastY 0
    set ::piDone {0 0 0 0}
    set ::piPins {16 22 28 34}
    piAnim $c
}

proc piAnim {c} {
    set t [expr {[clock milliseconds] - $::piT0}]
    # Rooms turn on at each tap, and each light is a GPIO pin.
    foreach i {0 1 2 3} cue {396 858 1320 1782} {
        set p [piEase [piClamp [expr {($t - $cue) / 240.0}]]]
        if {$p > 0 && [lindex $::piDone $i] < 1} {
            lassign [lindex $::piCards $i] x y w lit
            $c itemconfigure sw$i -fill [mix #d9d3ca #34c759 $p]
            set kx [expr {$x + $w - 56 + 20 * $p}]
            $c coords kn$i $kx [expr {$y+24}] [expr {$kx+22}] [expr {$y+46}]
            $c itemconfigure cd$i -fill [mix #ffffff #fff4dc $p]
            $c itemconfigure bulb$i -fill [mix #e7e2da #ffb020 $p]
            $c itemconfigure bs$i -fill [mix #a39b90 #ffffff $p]
            $c itemconfigure st$i -text $lit -fill #c0661f
            set k [lindex $::piPins $i]
            $c itemconfigure pin$k -fill #fff2a8 -outline #ffd34d
            $c itemconfigure ph$k -state normal
            lset ::piDone $i $p
        }
    }
    # Lit pins and bulbs breathe gently.
    set g [expr {0.5 + 0.5 * sin($t / 180.0)}]
    foreach i {0 1 2 3} k $::piPins {
        if {[lindex $::piDone $i] >= 1} {
            $c itemconfigure ph$k -fill [mix #6a4e10 #b08a1a $g]
            $c itemconfigure bulb$i -fill [mix #ffa412 #ffc24a $g]
        }
    }
    if {[lindex $::piDone 3] > 0} { $c itemconfigure porch -fill [mix #3a3220 #ffd27a [lindex $::piDone 3]]; $c itemconfigure camglow -fill [mix #13202c #2c3a3c [lindex $::piDone 3]] }
    # The touch ripple: one per tap, then the Evening scene button.
    set rip ""
    foreach i {0 1 2 3} cue {396 858 1320 1782} {
        if {$t >= $cue - 60 && $t < $cue + 320} { lassign [lindex $::piCards $i] x y w; set rip [list [expr {$x+$w-36}] [expr {$y+35}] [expr {($t - $cue + 60) / 380.0}] #ffffff] }
    }
    if {$t >= 2240 && $t < 2620} { lassign $::piEvening ex ey; set rip [list $ex $ey [expr {($t - 2240) / 380.0}] #f3f0eb] }
    if {$rip ne ""} {
        lassign $rip rx ry rp rbg
        set r [expr {8 + 30 * $rp}]
        $c coords tap [expr {$rx-$r}] [expr {$ry-$r}] [expr {$rx+$r}] [expr {$ry+$r}]
        $c itemconfigure tap -outline [mix #ff7a45 $rbg $rp]
    } else { $c itemconfigure tap -outline "" }
    # The ding: Evening scene lights up and a toast drops in.
    set q [piEase [piClamp [expr {($t - 2400) / 300.0}]]]
    if {$q > 0} {
        $c itemconfigure sc3 -fill [mix #ffffff #ff7a45 $q] -outline [mix #e4ded5 #ff7a45 $q]
        $c itemconfigure sct3 -fill [mix #3a3631 #ffffff $q]
        set ty [expr {$q * 92 - [piClamp [expr {($t - 3600) / 300.0}]] * 92}]
        $c move toast 0 [expr {$ty - $::piToastY}]
        set ::piToastY $ty
    }
    # Thermostat warms toward 21.5.
    set tp [piEase [piClamp [expr {$t / 3600.0}]]]
    set temp [expr {19.0 + 2.5 * $tp}]
    set ext [expr {-270 * ($temp - 10) / 20.0}]
    $c itemconfigure dial -extent $ext
    $c itemconfigure temp -text [format "%.1f°" $temp]
    set a [expr {(225 + $ext) * acos(-1) / 180}]
    set kx [expr {738 + 72*cos($a)}]; set ky [expr {212 - 72*sin($a)}]
    $c coords dknob [expr {$kx-8}] [expr {$ky-8}] [expr {$kx+8}] [expr {$ky+8}]
    # Energy curve draws in through the day.
    set ep [piClamp [expr {$t / 2800.0}]]
    set n [expr {max(2, int(41 * [piEase $ep]))}]
    set pts [lrange $::piEnergy 0 [expr {$n*2-1}]]
    $c coords eline $pts
    lassign [lrange $pts end-1 end] lx ly
    $c coords earea [list 268 504 {*}$pts $lx 504]
    $c coords edot [expr {$lx-4}] [expr {$ly-4}] [expr {$lx+4}] [expr {$ly+4}]
    $c itemconfigure kwh -text [format "%.1f kWh" [expr {8.4 * [piEase $ep]}]]
    # Sun rays turn, the camera ticks, and the cat walks the fence.
    set ra [expr {$t * 0.0008}]
    for {set k 0} {$k < 8} {incr k} {
        set a [expr {$ra + $k * acos(-1) / 4}]
        $c coords wray$k [expr {892 + 17*cos($a)}] [expr {154 + 17*sin($a)}] [expr {892 + 22*cos($a)}] [expr {154 + 22*sin($a)}]
    }
    $c itemconfigure camts -text [format "19:42:%02d" [expr {7 + $t / 1000}]]
    $c itemconfigure live -fill [expr {$t % 1000 < 600 ? "#ff3b30" : "#5a1414"}]
    $c itemconfigure clock -text [expr {$t % 1000 < 500 ? "19:42" : "19 42"}]
    set cx [expr {650 + 330 * [piClamp [expr {$t / 4200.0}]]}]
    $c move cat [expr {$cx - $::piCatX}] 0
    set ::piCatX $cx
    # Board LEDs.
    $c itemconfigure pwr -fill #ff3b30
    $c itemconfigure act -fill [expr {($t / 90) % 4 == 0 || ($t / 70) % 7 == 2 ? "#3cff5a" : "#0c3a10"}]
    $c itemconfigure ethA -fill [expr {($t / 120) % 3 ? "#3cdc3c" : "#1d5c1d"}]
    $c itemconfigure ethL -fill #ffb020
    later 16 [list piAnim $c]
}
