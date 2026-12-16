# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 7. Move: two phones, a fitness app and a weather app. A concept
# mock-up: it looks like an app and only plays a demo.

proc mobileClamp {v} { expr {max(0.0, min(1.0, $v))} }
proc mobileEase {p} { expr {$p <= 0 ? 0.0 : $p >= 1 ? 1.0 : 1 - pow(1 - $p, 3)} }

# A vertical gradient clipped to a rounded screen.
proc mobileGrad {c x0 y0 w h r a b} {
    for {set y 0} {$y < $h} {incr y 4} {
        set d [expr {$y < $r ? $r - $y : ($y + 4 > $h - $r ? $y + 4 - ($h - $r) : 0)}]
        set d [expr {min($d, $r)}]
        set in [expr {$r - sqrt(max(0.0, $r*$r - $d*$d))}]
        $c create rectangle [expr {$x0+$in}] [expr {$y0+$y}] [expr {$x0+$w-$in}] [expr {$y0+min($h,$y+4)}] -fill [mix $a $b [expr {$y/double($h)}]] -outline ""
    }
}
# The phone body: titanium rim, black bezel, buttons, and screen.
proc mobilePhone {c x0 y0 bg} {
    set w 300; set h 620
    shadow $c [expr {$x0-10}] [expr {$y0-4}] [expr {$x0+$w+10}] [expr {$y0+$h+16}] 56 #1a1426 16 #000000
    foreach {y0b y1b} {118 146 166 214 226 274} { rrect $c [expr {$x0-15}] [expr {$y0+$y0b}] [expr {$x0-8}] [expr {$y0+$y1b}] 2 -fill #5c5c62 -outline "" }
    rrect $c [expr {$x0+$w+8}] [expr {$y0+180}] [expr {$x0+$w+15}] [expr {$y0+262}] 2 -fill #5c5c62 -outline ""
    rrect $c [expr {$x0-11}] [expr {$y0-11}] [expr {$x0+$w+11}] [expr {$y0+$h+11}] 58 -fill #6e6e74 -outline ""
    rrect $c [expr {$x0-9}] [expr {$y0-9}] [expr {$x0+$w+9}] [expr {$y0+$h+9}] 56 -fill #2c2c30 -outline ""
    rrect $c [expr {$x0-6}] [expr {$y0-6}] [expr {$x0+$w+6}] [expr {$y0+$h+6}] 52 -fill #050505 -outline ""
    # The rim catches the warm key light on its left and top edges.
    $c create arc [expr {$x0-10}] [expr {$y0-10}] [expr {$x0+106}] [expr {$y0+106}] -start 95 -extent 80 -style arc -outline #c9a27a -width 2 -tags rimhi
    $c create line [expr {$x0-10}] [expr {$y0+60}] [expr {$x0-10}] [expr {$y0+$h-60}] -fill #8a7462 -width 2 -tags rimhi
    $c create line [expr {$x0+58}] [expr {$y0-10}] [expr {$x0+$w-58}] [expr {$y0-10}] -fill #b08c6a -width 2 -tags rimhi
    if {[llength $bg] == 1} {
        rrect $c $x0 $y0 [expr {$x0+$w}] [expr {$y0+$h}] 46 -fill $bg -outline ""
    } else {
        mobileGrad $c $x0 $y0 $w $h 46 {*}$bg
    }
}
# Dynamic island, status bar, and home indicator, drawn over the app.
proc mobileChrome {c x0 y0 fg} {
    rrect $c [expr {$x0+104}] [expr {$y0+11}] [expr {$x0+196}] [expr {$y0+39}] 14 -fill black -outline ""
    $c create oval [expr {$x0+176}] [expr {$y0+19}] [expr {$x0+188}] [expr {$y0+31}] -fill #10131c -outline ""
    $c create oval [expr {$x0+180}] [expr {$y0+23}] [expr {$x0+184}] [expr {$y0+27}] -fill #23304a -outline ""
    $c create text [expr {$x0+56}] [expr {$y0+26}] -text "9:41" -fill $fg -font {Helvetica 12 bold}
    foreach k {0 1 2 3} { $c create rectangle [expr {$x0+212+$k*5}] [expr {$y0+30-3-$k*2}] [expr {$x0+215+$k*5}] [expr {$y0+31}] -fill $fg -outline "" }
    foreach r {9 6 3} { $c create arc [expr {$x0+241-$r}] [expr {$y0+31-$r}] [expr {$x0+241+$r}] [expr {$y0+31+$r}] -start 50 -extent 80 -style pieslice -fill $fg -outline "" }
    foreach r {6 3} { $c create arc [expr {$x0+241-$r}] [expr {$y0+31-$r}] [expr {$x0+241+$r}] [expr {$y0+31+$r}] -start 50 -extent 80 -style arc -outline "" }
    rrect $c [expr {$x0+254}] [expr {$y0+21}] [expr {$x0+276}] [expr {$y0+32}] 3 -fill "" -outline $fg
    rrect $c [expr {$x0+256}] [expr {$y0+23}] [expr {$x0+270}] [expr {$y0+30}] 2 -fill $fg -outline ""
    $c create rectangle [expr {$x0+277}] [expr {$y0+24}] [expr {$x0+279}] [expr {$y0+29}] -fill $fg -outline ""
    rrect $c [expr {$x0+96}] [expr {$y0+606}] [expr {$x0+204}] [expr {$y0+611}] 3 -fill $fg -outline ""
}

proc mobileFitness {c x0 y0} {
    set ::mFx $x0; set ::mFy $y0
    $c create text [expr {$x0+20}] [expr {$y0+62}] -anchor w -text "TUESDAY, DEC 16" -fill #8e8e93 -font {Helvetica 9 bold}
    $c create text [expr {$x0+20}] [expr {$y0+86}] -anchor w -text "Summary" -fill white -font {Helvetica 24 bold}
    $c create oval [expr {$x0+250}] [expr {$y0+70}] [expr {$x0+280}] [expr {$y0+100}] -fill #ff9f0a -outline ""
    $c create text [expr {$x0+265}] [expr {$y0+85}] -text S -fill white -font {Helvetica 12 bold}
    $c create text [expr {$x0+20}] [expr {$y0+124}] -anchor w -text "Activity" -fill white -font {Helvetica 14 bold}
    rrect $c [expr {$x0+12}] [expr {$y0+138}] [expr {$x0+288}] [expr {$y0+322}] 16 -fill #1c1c1e -outline "" -tags fcard
    foreach t {Move Exercise Stand} col {#fa114f #92e82a #1eeaef} unit {CAL MIN HRS} i {0 1 2} {
        set y [expr {$y0+164+$i*52}]
        $c create text [expr {$x0+28}] $y -anchor w -text $t -fill white -font {Helvetica 11 bold}
        $c create text [expr {$x0+28}] [expr {$y+20}] -anchor w -text "0/[lindex {700 30 12} $i]$unit" -fill $col -font {Helvetica 15 bold} -tags fv$i
    }
    set cx [expr {$x0+208}]; set cy [expr {$y0+230}]
    foreach r {64 45 26} col {#fa114f #92e82a #1eeaef} dim {#3d0b18 #243a0d #0b3a3c} i {0 1 2} {
        $c create oval [expr {$cx-$r}] [expr {$cy-$r}] [expr {$cx+$r}] [expr {$cy+$r}] -outline $dim -width 16
        $c create arc [expr {$cx-$r}] [expr {$cy-$r}] [expr {$cx+$r}] [expr {$cy+$r}] -start 90 -extent -1 -style arc -outline $col -width 16 -tags fr$i -state hidden
        $c create oval [expr {$cx-8}] [expr {$cy-$r-8}] [expr {$cx+8}] [expr {$cy-$r+8}] -fill $col -outline "" -tags fs$i -state hidden
        $c create oval 0 0 0 0 -fill $col -outline "" -tags fe$i -state hidden
        $c create line 0 0 0 0 -fill [mix $col #000000 0.55] -width 2 -arrow last -arrowshape {4 5 3} -tags fa$i -state hidden
    }
    set ::mRing [list $cx $cy]
    $c create oval 0 0 0 0 -outline "" -width 2 -tags fpulse
    rrect $c [expr {$x0+70}] [expr {$y0+296}] [expr {$x0+230}] [expr {$y0+316}] 10 -fill #fa114f -outline "" -tags fbadge -state hidden
    $c create text [expr {$x0+150}] [expr {$y0+306}] -text "Move goal closed!" -fill white -font {Helvetica 9 bold} -tags fbadge -state hidden
    # Steps with an hourly chart.
    rrect $c [expr {$x0+12}] [expr {$y0+334}] [expr {$x0+288}] [expr {$y0+470}] 16 -fill #1c1c1e -outline ""
    $c create text [expr {$x0+28}] [expr {$y0+354}] -anchor w -text "Step Count" -fill white -font {Helvetica 11 bold}
    $c create text [expr {$x0+28}] [expr {$y0+380}] -anchor w -text "0" -fill #bf8cff -font {Helvetica 20 bold} -tags fsteps
    $c create text [expr {$x0+272}] [expr {$y0+354}] -anchor e -text "Today" -fill #8e8e93 -font {Helvetica 9}
    $c create line [expr {$x0+28}] [expr {$y0+456}] [expr {$x0+272}] [expr {$y0+456}] -fill #3a3a3c
    foreach h {00 06 12 18} k {0 6 12 18} { $c create text [expr {$x0+30+$k*10}] [expr {$y0+463}] -anchor w -text $h -fill #6e6e73 -font {Helvetica 7} }
    set ::mSteps {0 0 0 0 0 0.05 0.2 0.55 0.8 0.35 0.3 0.45 0.7 0.5 0.3 0.25 0.4 0.9 1.0 0.6 0.3 0.15 0.05 0}
    for {set k 0} {$k < 24} {incr k} { $c create rectangle 0 0 0 0 -fill #bf8cff -outline "" -tags fb$k }
    # Two small tiles.
    foreach t {"Distance" "Flights Climbed"} v {"5.2KM" "9FLOORS"} col {#64d2ff #ff9f0a} x {12 154} {
        rrect $c [expr {$x0+$x}] [expr {$y0+482}] [expr {$x0+$x+134}] [expr {$y0+556}] 16 -fill #1c1c1e -outline ""
        $c create text [expr {$x0+$x+14}] [expr {$y0+502}] -anchor w -text $t -fill white -font {Helvetica 10 bold}
        $c create text [expr {$x0+$x+14}] [expr {$y0+532}] -anchor w -text $v -fill $col -font {Helvetica 16 bold}
    }
    # Tab bar.
    $c create rectangle $x0 [expr {$y0+566}] [expr {$x0+300}] [expr {$y0+567}] -fill #2c2c2e -outline ""
    foreach t {Summary Fitness Sharing} x {60 150 240} col {#92e82a #8e8e93 #8e8e93} {
        $c create oval [expr {$x0+$x-8}] [expr {$y0+574}] [expr {$x0+$x+8}] [expr {$y0+590}] -outline $col -width 3
        $c create text [expr {$x0+$x}] [expr {$y0+598}] -text $t -fill $col -font {Helvetica 8}
    }
}

proc mobileWeather {c x0 y0} {
    set ::mWx $x0; set ::mWy $y0
    $c create text [expr {$x0+150}] [expr {$y0+78}] -text "Maple Harbor" -fill white -font {Helvetica 20}
    $c create text [expr {$x0+150}] [expr {$y0+136}] -text "21°" -fill white -font {Helvetica 60} -tags wtemp
    $c create text [expr {$x0+150}] [expr {$y0+184}] -text "Mostly Sunny" -fill #eaf4ff -font {Helvetica 13 bold}
    $c create text [expr {$x0+150}] [expr {$y0+204}] -text "H:24°  L:12°" -fill white -font {Helvetica 13 bold}
    # Sun with turning rays, clouds drifting past.
    set ::mSun [list [expr {$x0+246}] [expr {$y0+100}]]
    for {set k 0} {$k < 10} {incr k} { $c create line 0 0 0 0 -fill #ffe08a -width 3 -capstyle round -tags wray$k }
    lassign $::mSun sx sy
    $c create oval [expr {$sx-30}] [expr {$sy-30}] [expr {$sx+30}] [expr {$sy+30}] -fill #ffd34d -outline "" -tags wglow
    $c create oval [expr {$sx-22}] [expr {$sy-22}] [expr {$sx+22}] [expr {$sy+22}] -fill #ffc21a -outline ""
    foreach {tag x y s col} [list wc1 [expr {$x0+12}] [expr {$y0+128}] 1.0 #ffffff wc2 [expr {$x0+190}] [expr {$y0+70}] 0.6 #e3efff] {
        foreach {a b cc d} {0 10 34 34 18 0 56 34 40 12 70 34} { $c create oval [expr {$x+$a*$s}] [expr {$y+$b*$s}] [expr {$x+$cc*$s}] [expr {$y+$d*$s}] -fill $col -outline "" -tags $tag }
        $c create rectangle [expr {$x+16*$s}] [expr {$y+20*$s}] [expr {$x+56*$s}] [expr {$y+34*$s}] -fill $col -outline "" -tags $tag
    }
    set ::mCloud {0 0}
    # Hourly strip.
    set card #4a8fdc
    rrect $c [expr {$x0+12}] [expr {$y0+226}] [expr {$x0+288}] [expr {$y0+338}] 16 -fill $card -outline ""
    $c create text [expr {$x0+26}] [expr {$y0+242}] -anchor w -text "Sunny conditions will continue all day." -fill white -font {Helvetica 9}
    $c create line [expr {$x0+26}] [expr {$y0+256}] [expr {$x0+274}] [expr {$y0+256}] -fill #7ab0ea
    foreach h {Now 3PM 4PM 5PM 6PM 7PM} k {sun sun pcloud sun sun set} tt {21 22 22 21 19 17} i {0 1 2 3 4 5} {
        set x [expr {$x0+40+$i*44}]
        $c create text $x [expr {$y0+272}] -text $h -fill white -font [expr {$i ? {Helvetica 9} : {Helvetica 9 bold}}]
        mobileWx $c $k $x [expr {$y0+298}]
        $c create text $x [expr {$y0+324}] -text "$tt°" -fill white -font {Helvetica 12 bold}
    }
    # 7-day forecast with range bars.
    rrect $c [expr {$x0+12}] [expr {$y0+350}] [expr {$x0+288}] [expr {$y0+596}] 16 -fill $card -outline ""
    $c create text [expr {$x0+26}] [expr {$y0+366}] -anchor w -text "7-DAY FORECAST" -fill #d6e8ff -font {Helvetica 9 bold}
    rrect $c [expr {$x0+16}] [expr {$y0+471}] [expr {$x0+284}] [expr {$y0+499}] 10 -fill $card -outline "" -tags wsel -state hidden
    set ::mDays {}
    foreach d {Today Wed Thu Fri Sat Sun Mon} k {sun pcloud sun rain pcloud sun sun} lo {12 11 13 9 10 12 14} hi {24 21 23 15 18 22 25} i {0 1 2 3 4 5 6} {
        set y [expr {$y0+395+$i*30}]
        if {$i} { $c create line [expr {$x0+26}] [expr {$y-15}] [expr {$x0+274}] [expr {$y-15}] -fill #6ea6e6 }
        $c create text [expr {$x0+26}] $y -anchor w -text $d -fill white -font {Helvetica 12 bold}
        mobileWx $c $k [expr {$x0+98}] $y 0.8
        $c create text [expr {$x0+142}] $y -anchor e -text "$lo°" -fill #cfe3fb -font {Helvetica 12 bold}
        rrect $c [expr {$x0+150}] [expr {$y-3}] [expr {$x0+244}] [expr {$y+3}] 3 -fill #3a74bd -outline ""
        set a [expr {$x0+150+($lo-8)*94/18.0}]; set b [expr {$x0+150+($hi-8)*94/18.0}]
        $c create line $a $y $a $y -fill [mix #5ac8fa #ffb020 [expr {($hi-15)/10.0}]] -width 6 -capstyle round -tags wb$i
        $c create text [expr {$x0+276}] $y -anchor e -text "$hi°" -fill white -font {Helvetica 12 bold}
        lappend ::mDays [list $a $b $y]
    }
    $c create oval 0 0 0 0 -fill white -outline #3a74bd -width 2 -tags wnow -state hidden
    set ::mCard $card
}
# Small weather glyphs for the lists.
proc mobileWx {c kind x y {s 1.0}} {
    switch $kind {
        sun { $c create oval [expr {$x-7*$s}] [expr {$y-7*$s}] [expr {$x+7*$s}] [expr {$y+7*$s}] -fill #ffd34d -outline "" }
        set { $c create arc [expr {$x-8*$s}] [expr {$y-6*$s}] [expr {$x+8*$s}] [expr {$y+10*$s}] -start 0 -extent 180 -fill #ffb347 -outline ""; $c create line [expr {$x-11*$s}] [expr {$y+2*$s}] [expr {$x+11*$s}] [expr {$y+2*$s}] -fill white -width 2 }
        pcloud { mobileWx $c sun [expr {$x-3*$s}] [expr {$y-3*$s}] $s; mobileWx $c cloud [expr {$x+2*$s}] [expr {$y+2*$s}] $s }
        cloud {
            $c create oval [expr {$x-9*$s}] [expr {$y-2*$s}] [expr {$x+1*$s}] [expr {$y+7*$s}] -fill white -outline ""
            $c create oval [expr {$x-4*$s}] [expr {$y-7*$s}] [expr {$x+7*$s}] [expr {$y+5*$s}] -fill white -outline ""
            $c create oval [expr {$x+1*$s}] [expr {$y-2*$s}] [expr {$x+10*$s}] [expr {$y+7*$s}] -fill white -outline ""
        }
        rain {
            mobileWx $c cloud $x [expr {$y-3*$s}] $s
            foreach d {-5 0 5} { $c create line [expr {$x+$d*$s}] [expr {$y+6*$s}] [expr {$x+($d-2)*$s}] [expr {$y+11*$s}] -fill #a8d4ff -width 2 }
        }
    }
}

# The set: a dusk backdrop with a warm key light falling off behind the
# phones, lamps far off and out of focus, and a dark glossy surface
# with the contact shadows and soft reflections of the phones.
proc mobileStudio {c} {
    vgrad $c -40 0 1320 720 #07061a #2a1a2c 6
    for {set k 14} {$k >= 1} {incr k -1} {
        set rx [expr {60 + $k * 46}]; set ry [expr {40 + $k * 26}]
        $c create oval [expr {640-$rx}] [expr {330-$ry}] [expr {640+$rx}] [expr {330+$ry}] -outline "" \
            -fill [mix #1a1228 #6a3e34 [expr {0.75 * pow((15 - $k) / 14.0, 2.2)}]]
    }
    expr {srand(11)}
    foreach {x y r h} {90 170 46 0.08 190 300 30 0.10 1150 150 52 0.07 1060 320 34 0.09 60 470 38 0.06 1220 440 44 0.08 560 120 22 0.11 780 90 26 0.09} {
        foreach k {1 0.8 0.6} a {0.10 0.16 0.22} {
            set rr [expr {$r * $k}]
            $c create oval [expr {$x-$rr}] [expr {$y-$rr}] [expr {$x+$rr}] [expr {$y+$rr}] -outline "" -fill [mix #1e1428 [hsv $h 0.6 1.0] $a] -tags bokeh
        }
    }
    vgrad $c -40 676 1320 720 #1a1220 #0a0810 4
    $c create line -40 676 1320 676 -fill #4a3438
    foreach x0 {250 730} {
        foreach k {5 4 3 2 1} {
            set e [expr {$k * 7}]
            $c create oval [expr {$x0-$e}] [expr {670-$k*1.5}] [expr {$x0+300+$e}] [expr {684+$k*1.5}] -outline "" -fill [mix #1a1220 #000000 [expr {0.18 * (6 - $k)}]]
        }
    }
}

proc sceneMobile {} {
    set c [stage #0b0a18]
    set ::mT0 [clock milliseconds]
    $c configure -scrollregion {-40 0 1320 720} -confine 1
    $c xview moveto [expr {40.0 / 1360.0}]
    mobileStudio $c
    mobilePhone $c 250 50 #000000
    mobileFitness $c 250 50
    mobileChrome $c 250 50 white
    mobilePhone $c 730 50 {#2a6fcf #8ec4f2}
    mobileWeather $c 730 50
    mobileChrome $c 730 50 white
    $c create oval 0 0 0 0 -outline "" -width 3 -tags mtap
    mobileAnim $c
}

proc mobileAnim {c} {
    set t [expr {[clock milliseconds] - $::mT0}]
    set pi [expr {acos(-1)}]
    lassign $::mRing cx cy
    # Rings fill after the tap at 200; Move closes on the ding at 1400.
    foreach i {0 1 2} r {64 45 26} goal {1.0 0.9 0.83} dur {1200 1350 1450} max {700 30 12} unit {CAL MIN HRS} {
        set p [expr {$goal * [mobileEase [mobileClamp [expr {($t - 200) / double($dur)}]]]}]
        if {$p <= 0} continue
        $c itemconfigure fr$i -state normal -extent [expr {-min(359.9, 360 * $p)}]
        $c itemconfigure fs$i -state normal
        set a [expr {(90 - 360 * $p) * $pi / 180}]
        set ex [expr {$cx + $r*cos($a)}]; set ey [expr {$cy - $r*sin($a)}]
        $c coords fe$i [expr {$ex-8}] [expr {$ey-8}] [expr {$ex+8}] [expr {$ey+8}]
        $c itemconfigure fe$i -state normal
        set tx [expr {sin($a)}]; set ty [expr {cos($a)}]
        $c coords fa$i [expr {$ex-3*$tx}] [expr {$ey-3*$ty}] [expr {$ex+3*$tx}] [expr {$ey+3*$ty}]
        $c itemconfigure fa$i -state normal
        $c itemconfigure fv$i -text "[expr {int(round($max * $p))}]/$max$unit"
    }
    # The ding: a pulse around the rings and a badge.
    set q [mobileClamp [expr {($t - 1400) / 500.0}]]
    if {$q > 0 && $q < 1} {
        set r [expr {72 + 26 * $q}]
        $c coords fpulse [expr {$cx-$r}] [expr {$cy-$r}] [expr {$cx+$r}] [expr {$cy+$r}]
        $c itemconfigure fpulse -outline [mix #fa114f #1c1c1e $q]
    } else { $c itemconfigure fpulse -outline "" }
    if {$t >= 1400} { $c itemconfigure fbadge -state normal }
    # Steps climb and the chart grows.
    set sp [mobileEase [mobileClamp [expr {($t - 250) / 1600.0}]]]
    set n [expr {int(8432 * $sp)}]
    $c itemconfigure fsteps -text [format "%d,%03d" [expr {$n / 1000}] [expr {$n % 1000}]]
    for {set k 0} {$k < 24} {incr k} {
        set g [mobileEase [mobileClamp [expr {($t - 300 - $k * 40) / 500.0}]]]
        set x [expr {$::mFx + 30 + $k * 10}]
        set h [expr {max(1.5, 50 * [lindex $::mSteps $k] * $g)}]
        $c coords fb$k $x [expr {$::mFy + 455 - $h}] [expr {$x + 6}] [expr {$::mFy + 455}]
    }
    # Weather: rays turn, the sun breathes, clouds drift.
    lassign $::mSun sx sy
    set ra [expr {$t * 0.0007}]
    set br [expr {1 + 0.08 * sin($t / 300.0)}]
    for {set k 0} {$k < 10} {incr k} {
        set a [expr {$ra + $k * $pi / 5}]
        $c coords wray$k [expr {$sx + 34*$br*cos($a)}] [expr {$sy + 34*$br*sin($a)}] [expr {$sx + 42*$br*cos($a)}] [expr {$sy + 42*$br*sin($a)}]
    }
    set gr [expr {28 + 4 * sin($t / 300.0)}]
    $c coords wglow [expr {$sx-$gr}] [expr {$sy-$gr}] [expr {$sx+$gr}] [expr {$sy+$gr}]
    lassign $::mCloud c1 c2
    set n1 [expr {$t * 0.03}]; set n2 [expr {-$t * 0.018}]
    $c move wc1 [expr {$n1 - $c1}] 0
    $c move wc2 [expr {$n2 - $c2}] 0
    set ::mCloud [list $n1 $n2]
    # Range bars sweep in day by day.
    foreach d $::mDays i {0 1 2 3 4 5 6} {
        lassign $d a b y
        set g [mobileEase [mobileClamp [expr {($t - 500 - $i * 90) / 600.0}]]]
        $c coords wb$i $a $y [expr {$a + ($b - $a) * $g + 0.1}] $y
    }
    lassign [lindex $::mDays 0] a b y
    if {$t > 1200} {
        set nx [expr {$a + ($b - $a) * 0.75}]
        $c coords wnow [expr {$nx-5}] [expr {$y-5}] [expr {$nx+5}] [expr {$y+5}]
        $c itemconfigure wnow -state normal
    }
    # Tap at 2600 selects Friday.
    set fy [lindex [lindex $::mDays 3] 2]
    set s [mobileEase [mobileClamp [expr {($t - 2600) / 250.0}]]]
    if {$s > 0} {
        $c itemconfigure wsel -state normal -fill [mix $::mCard #7fb3ee $s]
    }
    # Touch ripples: the rings card at 200, Friday at 2600.
    set rip ""
    if {$t >= 140 && $t < 560} { set rip [list $cx $cy [expr {($t - 140) / 420.0}] #1c1c1e #ffffff] }
    if {$t >= 2540 && $t < 2960} { set rip [list [expr {$::mWx + 150}] $fy [expr {($t - 2540) / 420.0}] $::mCard #ffffff] }
    if {$rip ne ""} {
        lassign $rip rx ry rp rbg rfg
        set r [expr {10 + 34 * $rp}]
        $c coords mtap [expr {$rx-$r}] [expr {$ry-$r}] [expr {$rx+$r}] [expr {$ry+$r}]
        $c itemconfigure mtap -outline [mix $rfg $rbg $rp]
        $c raise mtap
    } else { $c itemconfigure mtap -outline "" }
    # The camera drifts slowly right across the set: a scroll of the
    # canvas view, so the items keep their own coordinates.
    set dx [expr {30.0 * [mobileEase [mobileClamp [expr {$t / 3200.0}]]]}]
    $c xview moveto [expr {(40.0 + $dx) / 1360.0}]
    later 8 [list mobileAnim $c]
}
