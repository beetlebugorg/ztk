# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 6. Draw: a vector editor, making the key art of Lamplighter. A concept mock-up: it looks like an app and only
# plays a demo.

# Tool palette glyphs.
proc drawTool {c kind x y col} {
    switch $kind {
        move  { $c create polygon [expr {$x-5}] [expr {$y-8}] [expr {$x-5}] [expr {$y+7}] [expr {$x-1}] [expr {$y+3}] [expr {$x+2}] [expr {$y+9}] [expr {$x+4}] [expr {$y+8}] [expr {$x+1}] [expr {$y+2}] [expr {$x+6}] [expr {$y+2}] -fill $col -outline "" }
        frame { foreach d {-4 4} { $c create line [expr {$x+$d}] [expr {$y-9}] [expr {$x+$d}] [expr {$y+9}] -fill $col -width 1.5; $c create line [expr {$x-9}] [expr {$y+$d}] [expr {$x+9}] [expr {$y+$d}] -fill $col -width 1.5 } }
        rect  { $c create rectangle [expr {$x-7}] [expr {$y-7}] [expr {$x+7}] [expr {$y+7}] -outline $col -width 2 }
        oval  { $c create oval [expr {$x-8}] [expr {$y-8}] [expr {$x+8}] [expr {$y+8}] -outline $col -width 2 }
        pen   { $c create polygon $x [expr {$y-9}] [expr {$x+6}] [expr {$y+1}] [expr {$x+2}] [expr {$y+7}] [expr {$x-2}] [expr {$y+7}] [expr {$x-6}] [expr {$y+1}] -fill "" -outline $col -width 2; $c create line $x [expr {$y-3}] $x [expr {$y+2}] -fill $col -width 2 }
        text  { $c create text $x $y -text T -fill $col -font {Helvetica 16} }
        hand  { $c create oval [expr {$x-6}] [expr {$y-4}] [expr {$x+6}] [expr {$y+8}] -fill $col -outline ""; foreach d {-5 -2 1 4} { $c create line [expr {$x+$d}] [expr {$y-8}] [expr {$x+$d}] $y -fill $col -width 2.5 -capstyle round } }
        cmt   { rrect $c [expr {$x-8}] [expr {$y-8}] [expr {$x+8}] [expr {$y+5}] 6 -fill "" -outline $col -width 2 }
    }
}
proc drawEye {c x y col} {
    $c create oval [expr {$x-7}] [expr {$y-4}] [expr {$x+7}] [expr {$y+4}] -outline $col -width 1.5
    $c create oval [expr {$x-2}] [expr {$y-2}] [expr {$x+2}] [expr {$y+2}] -fill $col -outline ""
}
proc drawLock {c x y col} {
    $c create rectangle [expr {$x-5}] [expr {$y-1}] [expr {$x+5}] [expr {$y+6}] -fill $col -outline ""
    $c create arc [expr {$x-4}] [expr {$y-7}] [expr {$x+4}] [expr {$y+3}] -start 0 -extent 180 -style arc -outline $col -width 1.5
}
proc sceneDraw {} {
    set c [stage #1f1f22]
    set ::drawC $c
    # Top bar.
    $c create rectangle 0 0 1280 44 -fill #2a2a2e -outline ""
    $c create line 0 44 1280 44 -fill #3a3a40
    $c create polygon 18 30 26 12 34 30 -fill #a78bfa -outline ""
    $c create oval 22 22 38 38 -fill #f472b6 -outline ""
    foreach {t x} {File 64 Edit 100 Object 140 Type 186 View 224} { $c create text $x 22 -text $t -fill #c9c9d1 -font {Helvetica 10} }
    $c create text 640 22 -text "Lamplighter Poster  /  Cover" -fill #ececf1 -font {Helvetica 11 bold}
    $c create text 760 22 -anchor w -text "▾" -fill #8d8d97 -font {Helvetica 10}
    foreach x {1080 1100 1120} col {#f59e0b #34d399 #60a5fa} k {M A R} {
        $c create oval [expr {$x-11}] 11 [expr {$x+11}] 33 -fill $col -outline #2a2a2e -width 2
        $c create text $x 22 -text $k -fill #111111 -font {Helvetica 9 bold}
    }
    rrect $c 1144 10 1206 34 6 -fill #7c5cff -outline ""
    $c create text 1175 22 -text Share -fill white -font {Helvetica 10 bold}
    $c create text 1250 22 -text "100%" -fill #c9c9d1 -font {Helvetica 10}
    # Tool palette.
    $c create rectangle 0 45 48 720 -fill #2a2a2e -outline ""
    $c create line 48 45 48 720 -fill #3a3a40
    rrect $c 6 0 42 36 6 -fill #7c5cff -outline "" -tags toolhl
    set ::drawToolY {}
    set y 76
    foreach k {move frame rect oval pen text hand cmt} {
        dict set ::drawToolY $k $y
        drawTool $c $k 24 $y #d4d4dc
        incr y 44
    }
    # Layers panel.
    $c create rectangle 49 45 280 720 -fill #26262a -outline ""
    $c create line 280 45 280 720 -fill #3a3a40
    foreach {t x on} {Layers 66 1 Assets 130 0 Pages 190 0} { $c create text $x 64 -anchor w -text $t -fill [expr {$on ? "#ffffff" : "#8d8d97"}] -font {Helvetica 10 bold} }
    $c create line 66 76 112 76 -fill #7c5cff -width 2
    $c create text 66 100 -anchor w -text "▾  #  Cover" -fill #ececf1 -font {Helvetica 10 bold}
    set ::drawRows 0
    drawRow $c Background sky 0
    # Canvas area with rulers.
    $c create rectangle 281 45 1000 720 -fill #1b1b1e -outline ""
    $c create rectangle 281 45 1000 62 -fill #26262a -outline ""
    $c create rectangle 281 62 298 720 -fill #26262a -outline ""
    for {set x 300} {$x < 1000} {incr x 10} {
        set h [expr {$x % 100 == 0 ? 8 : ($x % 50 == 0 ? 5 : 3)}]
        $c create line $x [expr {62-$h}] $x 62 -fill #55555e
        if {$x % 100 == 0} { $c create text [expr {$x+3}] 50 -anchor w -text [expr {$x-340}] -fill #77777f -font {Helvetica 7} }
    }
    for {set y 70} {$y < 720} {incr y 10} {
        set h [expr {$y % 100 == 0 ? 8 : ($y % 50 == 0 ? 5 : 3)}]
        $c create line [expr {298-$h}] $y 298 $y -fill #55555e
    }
    # Artboard with a sky gradient and soft hills.
    $c create text 340 86 -anchor sw -text "Lamplighter  •  key art  •  1080 × 1080" -fill #9b9ba5 -font {Helvetica 9}
    shadow $c 340 92 952 704 0 #1b1b1e 12
    vgrad $c 340 92 952 704 #1d2b64 #f8b195 8
    $c create polygon 340 600 460 540 600 580 760 520 952 590 952 704 340 704 -smooth 1 -fill #2d1b4e -outline ""
    $c create polygon 340 650 520 610 700 640 860 600 952 630 952 704 340 704 -smooth 1 -fill #1a1033 -outline ""
    for {set i 0} {$i < 30} {incr i} {
        set x [expr {350 + ($i * 137) % 590}]; set y [expr {100 + ($i * 71) % 260}]
        $c create oval $x $y [expr {$x+2}] [expr {$y+2}] -fill #fff7d6 -outline ""
    }
    # Shapes that the demo draws; empty until then.
    $c create rectangle 0 0 0 0 -fill #2b2140 -outline "" -tags shpcard
    $c create oval 0 0 0 0 -fill #ffd166 -outline "" -tags shpsun
    $c create line 0 0 0 0 -fill #ffffff -width 5 -capstyle round -smooth 1 -tags shppath -state hidden
    $c create text 646 470 -text "LAMPLIGHTER" -fill #fff3c4 -font {Helvetica 34 bold} -tags shptitle -state hidden
    # Smart guides, size badge, selection box, handles, pen dots.
    $c create line 646 92 646 704 -fill #ff3d9a -dash {4 3} -tags guidev -state hidden
    $c create line 340 0 952 0 -fill #ff3d9a -dash {4 3} -tags guideh -state hidden
    $c create rectangle 0 0 0 0 -outline #7c5cff -width 1.5 -tags selbox -state hidden
    for {set k 0} {$k < 8} {incr k} { $c create rectangle 0 0 0 0 -fill white -outline #7c5cff -width 1.5 -tags [list hnd hnd$k] -state hidden }
    rrect $c 0 0 76 18 4 -fill #7c5cff -outline "" -tags [list badge badgebg] -state hidden
    $c create text 0 0 -text "" -fill white -font {Helvetica 9 bold} -tags [list badge badgetx] -state hidden
    # Inspector.
    $c create rectangle 1001 45 1280 720 -fill #26262a -outline ""
    $c create line 1001 45 1001 720 -fill #3a3a40
    foreach {t x on} {Design 1018 1 Prototype 1080 0 Inspect 1160 0} { $c create text $x 64 -anchor w -text $t -fill [expr {$on ? "#ffffff" : "#8d8d97"}] -font {Helvetica 10 bold} }
    $c create text 1018 98 -anchor w -text "Rectangle" -fill #ececf1 -font {Helvetica 10 bold} -tags insname
    foreach {k x y} {X 1018 128 Y 1146 128 W 1018 160 H 1146 160 ∠ 1018 192 R 1146 192} {
        rrect $c $x [expr {$y-12}] [expr {$x+116}] [expr {$y+12}] 4 -fill #303036 -outline ""
        $c create text [expr {$x+10}] $y -text $k -fill #8d8d97 -font {Helvetica 9}
        $c create text [expr {$x+26}] $y -anchor w -text 0 -fill #ececf1 -font {Helvetica 10} -tags ins$k
    }
    $c itemconfigure insR -text 12
    $c itemconfigure ins∠ -text "0°"
    foreach {t y} {Fill 232 Stroke 318 Effects 404 Export 480} {
        $c create line 1010 [expr {$y-16}] 1272 [expr {$y-16}] -fill #3a3a40
        $c create text 1018 $y -anchor w -text $t -fill #ececf1 -font {Helvetica 10 bold}
        $c create text 1260 $y -anchor e -text + -fill #8d8d97 -font {Helvetica 13}
    }
    rrect $c 1018 252 1262 278 4 -fill #303036 -outline ""
    rrect $c 1024 257 1040 273 3 -fill #fde68a -outline "" -tags insfill
    $c create text 1050 265 -anchor w -text "FDE68A" -fill #ececf1 -font {Helvetica 10} -tags inshex
    $c create text 1232 265 -anchor e -text "100 %" -fill #ececf1 -font {Helvetica 10}
    drawEye $c 1250 265 #8d8d97
    rrect $c 1018 338 1262 364 4 -fill #303036 -outline ""
    rrect $c 1024 343 1040 359 3 -fill #1a1033 -outline ""
    $c create text 1050 351 -anchor w -text "1A1033" -fill #ececf1 -font {Helvetica 10}
    $c create text 1180 351 -anchor e -text "2 px" -fill #ececf1 -font {Helvetica 10}
    $c create text 1232 351 -anchor e -text Inside -fill #8d8d97 -font {Helvetica 9}
    $c create text 1018 430 -anchor w -text "☑  Drop shadow   0, 8, 24" -fill #c9c9d1 -font {Helvetica 10}
    rrect $c 1018 500 1262 526 4 -fill #303036 -outline ""
    $c create text 1030 513 -anchor w -text "2x    PNG    ▾" -fill #c9c9d1 -font {Helvetica 10}
    rrect $c 1018 536 1262 564 4 -fill #3a3a42 -outline ""
    $c create text 1140 550 -text "Export Cover" -fill #ececf1 -font {Helvetica 10 bold}
    $c create text 1018 600 -anchor w -text "Color palette" -fill #8d8d97 -font {Helvetica 9}
    set x 1018
    foreach col {#1d2b64 #2d1b4e #f8b195 #fde68a #fb7185 #a78bfa #34d399 #60a5fa} {
        rrect $c $x 614 [expr {$x+24}] 638 5 -fill $col -outline ""
        incr x 30
    }
    # The cursor goes on top.
    $c create polygon 0 0 0 0 0 0 -fill black -outline white -width 1.5 -tags cursor
    set ::drawCur {640 380}
    drawCursorAt $c 640 380
    drawTool! $c move
    drawTick $c [clock milliseconds] 0
}
proc drawCursorAt {c x y} {
    set ::drawCur [list $x $y]
    $c coords cursor $x $y $x [expr {$y+17}] [expr {$x+4}] [expr {$y+13}] [expr {$x+7}] [expr {$y+20}] [expr {$x+10}] [expr {$y+19}] [expr {$x+7}] [expr {$y+12}] [expr {$x+12}] [expr {$y+12}]
    $c raise cursor
}
proc drawRow {c name kind sel} {
    set y [expr {124 + $::drawRows * 30}]
    $c create rectangle 52 [expr {$y-13}] 278 [expr {$y+13}] -fill [expr {$sel ? "#3b3562" : "#26262a"}] -outline "" -tags [list row row$name]
    switch $kind {
        sky  { $c create rectangle 82 [expr {$y-6}] 94 [expr {$y+6}] -fill #f8b195 -outline "" }
        rect { $c create rectangle 82 [expr {$y-6}] 94 [expr {$y+6}] -outline #c9c9d1 -width 1.5 }
        oval { $c create oval 82 [expr {$y-6}] 94 [expr {$y+6}] -outline #c9c9d1 -width 1.5 }
        pen  { $c create line 82 [expr {$y+4}] 88 [expr {$y-5}] 94 [expr {$y+4}] -fill #c9c9d1 -width 1.5 -smooth 1 }
        text { $c create text 88 $y -text T -fill #c9c9d1 -font {Helvetica 10 bold} }
    }
    $c create text 104 $y -anchor w -text $name -fill #ececf1 -font {Helvetica 10}
    drawEye $c 244 $y #8d8d97
    drawLock $c 264 $y [expr {$kind eq "sky" ? "#c9c9d1" : "#4a4a52"}]
    incr ::drawRows
}
proc drawSelectRow {c name} {
    $c itemconfigure row -fill #26262a
    $c itemconfigure row$name -fill #3b3562
}
proc drawTool! {c k} {
    set y [dict get $::drawToolY $k]
    $c coords toolhl [lindex [rrectPts 6 [expr {$y-18}] 42 [expr {$y+18}] 6] 0]
}
proc rrectPts {x0 y0 x1 y1 r} {
    list [list [expr {$x0+$r}] $y0 [expr {$x1-$r}] $y0 $x1 $y0 $x1 [expr {$y0+$r}] $x1 [expr {$y1-$r}] $x1 $y1 [expr {$x1-$r}] $y1 [expr {$x0+$r}] $y1 $x0 $y1 $x0 [expr {$y1-$r}] $x0 [expr {$y0+$r}] $x0 $y0]
}
# Selection box and eight handles around a bbox.
proc drawSel {c x0 y0 x1 y1} {
    $c coords selbox $x0 $y0 $x1 $y1
    set mx [expr {($x0+$x1)/2.0}]; set my [expr {($y0+$y1)/2.0}]
    set k 0
    foreach {x y} [list $x0 $y0 $mx $y0 $x1 $y0 $x1 $my $x1 $y1 $mx $y1 $x0 $y1 $x0 $my] {
        $c coords hnd$k [expr {$x-4}] [expr {$y-4}] [expr {$x+4}] [expr {$y+4}]
        incr k
    }
    $c itemconfigure selbox -state normal
    $c itemconfigure hnd -state normal
    $c raise selbox; $c raise hnd
}
proc drawBadge {c x y txt} {
    $c coords badgebg {*}[lindex [rrectPts [expr {$x-38}] $y [expr {$x+38}] [expr {$y+18}] 4] 0]
    $c coords badgetx $x [expr {$y+9}]
    $c itemconfigure badgetx -text $txt
    $c itemconfigure badge -state normal
    $c raise badge
}
proc drawIns {c name x y w h} {
    $c itemconfigure insname -text $name
    foreach k {X Y W H} v [list [expr {int($x-340)}] [expr {int($y-92)}] [expr {int($w)}] [expr {int($h)}]] { $c itemconfigure ins$k -text $v }
}
# Smooth ease between two points.
proc drawE {a b t} { expr {$a + ($b - $a) * ($t < 0.5 ? 2*$t*$t : 1 - pow(-2*$t + 2, 2)/2)} }
# The demo, one frame each 30 ms.
proc drawAnim {c n} {
    lassign $::drawCur cx cy
    if {$n <= 8} {
        # To the rectangle tool.
        set t [expr {$n/8.0}]
        drawCursorAt $c [drawE 640 24 $t] [drawE 380 164 $t]
        if {$n == 8} { drawTool! $c rect }
    } elseif {$n <= 14} {
        set t [expr {($n-8)/6.0}]
        drawCursorAt $c [drawE 24 420 $t] [drawE 164 170 $t]
    } elseif {$n <= 30} {
        # Drag a card.
        set t [expr {($n-14)/16.0}]
        set x1 [drawE 620 672 $t]; set y1 [drawE 330 640 $t]
        $c coords shpcard 620 330 $x1 $y1
        $c raise shpcard; $c raise shptitle
        drawCursorAt $c $x1 $y1
        drawBadge $c [expr {($x1+620)/2}] [expr {$y1+8}] "[expr {int($x1-620)}] × [expr {int($y1-330)}]"
        drawSel $c 620 330 $x1 $y1
        drawIns $c Rectangle 620 330 [expr {$x1-620}] [expr {$y1-330}]
        $c itemconfigure guidev -state [expr {abs(($x1+620)/2.0 - 646) < 3 ? "normal" : "hidden"}]
        if {$n == 30} { $c itemconfigure badge -state hidden; drawRow $c "Lamp post" rect 1; drawSelectRow $c "Lamp post" }
    } elseif {$n <= 38} {
        # To the ellipse tool.
        set t [expr {($n-30)/8.0}]
        drawCursorAt $c [drawE 872 24 $t] [drawE 560 208 $t]
        $c itemconfigure selbox -state hidden; $c itemconfigure hnd -state hidden
        if {$n == 38} { drawTool! $c oval }
    } elseif {$n <= 44} {
        set t [expr {($n-38)/6.0}]
        drawCursorAt $c [drawE 24 596 $t] [drawE 208 250 $t]
    } elseif {$n <= 58} {
        # Drag a sun, with smart guides snapping to the card center.
        set t [expr {($n-44)/14.0}]
        set d [drawE 0 100 $t]
        set x1 [expr {596+$d}]; set y1 [expr {250+$d}]
        $c coords shpsun 596 250 $x1 $y1
        $c raise shpsun
        drawCursorAt $c $x1 $y1
        drawSel $c 596 250 $x1 $y1
        drawBadge $c [expr {596+$d/2}] [expr {$y1+8}] "[expr {int($d)}] × [expr {int($d)}]"
        drawIns $c Ellipse 596 250 $d $d
        set mx [expr {596+$d/2}]
        $c itemconfigure guidev -state [expr {abs($mx - 646) < 6 ? "normal" : "hidden"}]
        $c coords guideh 340 300 952 300
        $c itemconfigure guideh -state [expr {abs(250+$d/2 - 300) < 6 ? "normal" : "hidden"}]
        $c raise guidev; $c raise guideh
        if {$n == 58} { $c itemconfigure badge -state hidden; drawRow $c Glow oval 1; drawSelectRow $c Glow }
    } elseif {$n <= 64} {
        set t [expr {($n-58)/6.0}]
        drawCursorAt $c [drawE 696 24 $t] [drawE 350 252 $t]
        $c itemconfigure guidev -state hidden; $c itemconfigure guideh -state hidden
        $c itemconfigure selbox -state hidden; $c itemconfigure hnd -state hidden
        if {$n == 64} { drawTool! $c pen; set ::drawPath {} }
    } elseif {$n <= 88} {
        # Pen: a wave across the card, point by point.
        set t [expr {($n-64)/24.0}]
        set x [expr {350 + 592*$t}]; set y [expr {652 - 18*sin($t*5.0)}]
        lappend ::drawPath $x $y
        if {[llength $::drawPath] >= 4} {
            $c coords shppath {*}$::drawPath
            $c itemconfigure shppath -state normal -fill #ffb347
            $c raise shppath
        }
        drawCursorAt $c $x $y
        if {$n == 88} { drawRow $c Lane pen 1; drawSelectRow $c Lane; $c itemconfigure shptitle -state normal; $c raise shptitle; drawRow $c Title text 0 }
    } elseif {$n <= 96} {
        # Back to the sun to recolor it.
        set t [expr {($n-88)/8.0}]
        drawCursorAt $c [drawE 942 660 $t] [drawE 652 300 $t]
        if {$n == 90} { drawTool! $c move }
        if {$n == 96} { drawSel $c 596 250 696 350; drawSelectRow $c Glow; drawIns $c Ellipse 596 250 100 100 }
    } elseif {$n <= 104} {
        set t [expr {($n-96)/8.0}]
        drawCursorAt $c [drawE 660 1032 $t] [drawE 300 265 $t]
    } elseif {$n <= 120} {
        # Hue sweep on the fill swatch.
        set t [expr {($n-104)/16.0}]
        set col [hsv [expr {0.02 + 0.12*$t}] [expr {0.75 - 0.15*$t}] 1.0]
        $c itemconfigure shpsun -fill $col
        $c itemconfigure insfill -fill $col
        $c itemconfigure inshex -text [string toupper [string range $col 1 end]]
        drawCursorAt $c [expr {1032 + 3*sin($n*0.5)}] 265
    } else {
        drawCursorAt $c [expr {$cx + 0.6}] [expr {$cy + 0.2}]
        if {$n > 200} return
    }
    # When the lane is down the lamplighter is placed on it and walks,
    # on a loop of his own at 120 frames a second.
    if {$n == 88} { mascot $c dm; drawRow $c Lamplighter rect 0; drawMascot $c [clock milliseconds] }
}
# The clock paces the demo: each step is 30 ms of film time, and a late
# tick runs the steps it missed, so no step is skipped.
proc drawTick {c t0 n} {
    if {![winfo exists $c]} return
    set due [expr {([clock milliseconds] - $t0) / 30}]
    while {$n <= $due && $n <= 201} { drawAnim $c $n; incr n }
    if {$n <= 201} { later 8 [list drawTick $c $t0 $n] }
}

proc drawMascot {c t0} {
    if {![winfo exists $c]} return
    set t [expr {min(1.0, ([clock milliseconds] - $t0) / 2400.0)}]
    set x [expr {360 + 200 * (1 - pow(1 - $t, 2))}]
    mascotAt $c dm $x [expr {652 - 18*sin(($x-350)/592.0*5.0)}] 3.4 1 [expr {$t < 0.9}] [seg $t 0.9 1.0]
    $c raise dm; $c raise cursor
    later 8 [list drawMascot $c $t0]
}
