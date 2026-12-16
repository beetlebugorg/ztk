# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 12. The finale, a bar before the drop. A street of Lamplighter
# (docs/toys/lamplighter.tcl and docs/games/lamplighter/) at 3.2 times
# the size of the game: its sky of 20 bands, its hills and roofs, a lamp,
# its palettes of dusk and night. The night has fallen. The lamplighter
# walks up to the one lamp and touches it on the drop. It catches and
# pushes the night back, and its light floods the scene the way a real
# light does: a warm falloff over the ground, the roofs and the post,
# with soft cast shadows. The light reveals the title. Then it holds.
#
# Each frame (8 ms) sets colors and coordinates only; the items are made
# one time, at the start.

set ::finS 3.2
set ::lampN 1
proc lampX {k} { expr {800 + $k * 300} }
proc finY {gy} { expr {$gy * $::finS} }
array set ::fdusk {sky0 #24204a sky1 #4a3366 sky2 #9a4f6e sky3 #e0885e hill #3a2c52 hill2 #2c2242 ground #241b36 edge #6f5a8f}
array set ::fnight {sky0 #080a1c sky1 #10142e sky2 #1a1d3e sky3 #262650 hill #141530 hill2 #0f1026 ground #0c0b1a edge #2e2c52}

# The color of BASE at X,Y with the lights of ::finL ({x y a R} each)
# added: warm light that falls off as 1 / (1 + (d/R)^2). SKIP leaves one
# light out, for the shadow it casts.
proc finShade {base x y {skip -1}} {
    scan $base #%2x%2x%2x r g b
    set L 0.0
    set i 0
    foreach {lx ly a R} $::finL {
        if {$i != $skip && $a > 0} {
            set dx [expr {$x - $lx}]; set dy [expr {($y - $ly) * 1.4}]
            set L [expr {$L + $a / (1.0 + ($dx*$dx + $dy*$dy) / ($R*$R))}]
        }
        incr i
    }
    set L [expr {min(1.5, $L)}]
    hex [expr {$r + $L * ($r * 0.8 + 120)}] [expr {$g + $L * ($g * 0.6 + 72)}] [expr {$b + $L * ($b * 0.3 + 16)}]
}
proc finPal {k t} { mix $::fdusk($k) $::fnight($k) $t }

proc sceneFinale {} {
    set S $::finS
    set c [stage $::fnight(sky0)]
    # The sky, as the game paints it, and its stars.
    for {set k 0} {$k < 20} {incr k} {
        $c create rectangle 0 [finY [expr {$k * 9}]] 1280 [expr {$k == 19 ? 720 : [finY [expr {($k + 1) * 9}]]}] -width 0 -tags [list sky sky$k]
    }
    for {set k 0} {$k < 26} {incr k} {
        set x [expr {(($k * 131 + 57) % 400) * $S}]; set y [expr {(($k * 37 + 11) % 40) * $S}]
        $c create rectangle $x $y [expr {$x + 2 * $S}] [expr {$y + 2 * $S}] -width 0 -tags star
    }
    # Two lines of hills, then the roofs of the town with their windows.
    set pts {}; for {set x 0} {$x <= 440} {incr x 40} { lappend pts [expr {$x * $S}] [finY [expr {150 + 18 * sin(($x + 90) / 70.0)}]] }
    $c create polygon 0 720 {*}$pts 1280 720 -width 0 -tags hill
    set pts {}; for {set x 0} {$x <= 430} {incr x 30} { lappend pts [expr {$x * $S}] [finY [expr {170 + 10 * sin(($x * 1.7 + 40) / 50.0)}]] }
    $c create polygon 0 720 {*}$pts 1280 720 -width 0 -tags hill2
    set ::finItems {}
    for {set x 10} {$x < 400} {incr x 70} {
        set w [expr {30 + ($x * 7 + 1) % 20}]; set top [expr {150 + ($x * 3 + 5) % 20}]
        set id [$c create polygon [expr {$x*$S}] [finY 196] [expr {$x*$S}] [finY $top] [expr {($x + $w / 2.0)*$S}] [finY [expr {$top - 14}]] [expr {($x + $w)*$S}] [finY $top] [expr {($x + $w)*$S}] [finY 196] -width 0]
        lappend ::finItems $id hill2 [expr {($x + $w / 2.0) * $S}] [finY [expr {$top + 20}]]
        $c create rectangle [expr {($x + 8)*$S}] [finY [expr {$top + 8}]] [expr {($x + 13)*$S}] [finY [expr {$top + 14}]] -width 0 -fill #e8b86a -tags window
    }
    # The street in strips, so the pools of light have soft edges.
    for {set x 0} {$x < 1280} {incr x 16} {
        foreach {ya yb key} [list [finY 196] [finY 199] edge [finY 199] 660 ground 660 690 ground 690 720 ground] {
            set id [$c create rectangle $x $ya [expr {$x + 16}] $yb -width 0]
            lappend ::finItems $id $key [expr {$x + 8}] [expr {($ya + $yb) / 2.0}]
        }
    }
    # The shadows that the posts cast, away from each lit neighbor.
    for {set k 0} {$k < $::lampN} {incr k} {
        foreach j {-1 1} { $c create polygon 0 0 0 0 0 0 -width 0 -tags [list shad shad$k$j] }
    }
    $c create polygon 0 0 0 0 0 0 -width 0 -tags mshad
    # The lamps of the game: six rings of glow, a post, the glass, a cap.
    set ::finLampY [finY 166]
    for {set k 0} {$k < $::lampN} {incr k} {
        set x [lampX $k]; set y $::finLampY
        foreach r {40 33 27 21 15 10} j {6 5 4 3 2 1} {
            set r [expr {$r * $S}]
            $c create oval [expr {$x - $r}] [expr {$y - $r}] [expr {$x + $r}] [expr {$y + $r}] -width 0 -state hidden -tags [list glow glow$k g$k-$j]
        }
        set id [$c create rectangle [expr {$x - $S}] [expr {$y + 6*$S}] [expr {$x + $S}] [expr {$y + 30*$S}] -width 0 -fill #1a1426]
        lappend ::finItems $id #1a1426 $x [expr {$y + 20*$S}]
        $c create polygon [expr {$x - 6*$S}] [expr {$y - 4*$S}] [expr {$x + 6*$S}] [expr {$y - 4*$S}] [expr {$x + 4*$S}] [expr {$y + 6*$S}] [expr {$x - 4*$S}] [expr {$y + 6*$S}] -fill #4c4466 -outline #1a1426 -width $S -tags [list lamp lamp$k]
        $c create polygon [expr {$x - 8*$S}] [expr {$y - 4*$S}] $x [expr {$y - 10*$S}] [expr {$x + 8*$S}] [expr {$y - 4*$S}] -fill #1a1426 -width 0 -tags post
    }
    mascot $c fm
    $c create text 640 190 -text "ztk" -fill $::fnight(sky0) -font {Helvetica 84 bold} -tags endT
    $c create text 640 266 -text "Imagine what you could build." -fill $::fnight(sky0) -font {Helvetica 24} -tags endZ
    $c create text 640 704 -text "All apps shown are concept mock-ups made to explore ztk. Names and data are fictional." -fill $::fnight(ground) -font {Helvetica 11} -tags endD
    set ::finB0 [expr {round([beatPos])}]
    set ::finL {}
    finaleAnim $c
}

# The scene starts a bar before the drop. He walks up to the one lamp,
# hops (the game's squash and stretch), and his flame touches the glass
# on the drop. It catches, and its light floods the scene and reveals
# the title. Then the scene holds, lit.
proc finaleAnim {c} {
    if {![winfo exists $c]} return
    set S $::finS
    set now [el]
    set drop $::beat(drop)
    set s 4.8
    set w0 [seg $now [expr {$drop - 1900}] [expr {$drop - 650}]]
    set walking [expr {$w0 > 0 && $w0 < 0.97}]
    set mx [expr {-60 + ([lampX 0] - 7 * $s + 60) * (1 - pow(1 - $w0, 2.2))}]
    set lift [seg $now [expr {$drop - 520}] [expr {$drop + 80}]]
    # The lamp catches on the drop, fast but with no pop.
    set a [expr {1 - pow(1 - [seg $now $drop [expr {$drop + 420}]], 3)}]
    set lit $a
    set ::finL [list [lampX 0] $::finLampY $a [expr {110.0 * $S}]]
    set sum [expr {3.0 * $a}]
    $c itemconfigure lamp0 -fill [mix #4c4466 #ffd27a $a]
    $c itemconfigure glow0 -state [expr {$a > 0 ? "normal" : "hidden"}]
    set ::finA(0) $a
    # The lamp pushes the night back, as in the game: here it is the
    # last lamp of the film, and it pushes back as much as three.
    set dark [expr {1.0 - 0.22 * $sum}]
    set t [ease $dark]
    for {set k 0} {$k < 20} {incr k} {
        set v [expr {$k / 19.0 * 3}]; set a [expr {min(2, int($v))}]; set fr [expr {$v - $a}]
        $c itemconfigure sky$k -fill [mix [mix $::fdusk(sky$a) $::fdusk(sky[expr {$a + 1}]) $fr] [mix $::fnight(sky$a) $::fnight(sky[expr {$a + 1}]) $fr] $t]
    }
    foreach k {hill hill2} { $c itemconfigure $k -fill [finPal $k $t] }
    $c itemconfigure star -fill [mix [finPal sky0 $t] #dcd6ff [expr {($t - 0.3) * 1.6}]]
    set sky [finPal sky1 $t]
    for {set k 0} {$k < $::lampN} {incr k} {
        foreach j {6 5 4} { $c itemconfigure g$k-$j -state hidden }
        foreach j {3 2 1} fa {0.29 0.4 0.56} {
            $c itemconfigure g$k-$j -fill [mix $sky #ffd27a [expr {$fa * $::finA($k)}]]
        }
    }
    # His own flame is a small light too.
    if {[info exists ::mascotFlame(fm)]} {
        lassign $::mascotFlame(fm) fx fy
        lappend ::finL $fx $fy 0.3 [expr {18.0 * $S}]
    }
    foreach {id key x y} $::finItems {
        set base [expr {[string index $key 0] eq "#" ? $key : [finPal $key $t]}]
        $c itemconfigure $id -fill [finShade $base $x $y]
    }
    # The post shadows: away from each lit neighbor, as dark as that
    # lamp is bright there.
    set gy [finY 196]
    for {set k 0} {$k < $::lampN} {incr k} {
        set x [lampX $k]
        foreach j {-1 1} {
            set n [expr {$k - $j}]
            set a [expr {$n >= 0 && $n < $::lampN ? $::finA($n) : 0.0}]
            set len [expr {150 * $a}]
            $c coords shad$k$j [expr {$x - 3}] $gy [expr {$x + 3}] $gy [expr {$x + $j*$len + $j*8}] 700 [expr {$x + $j*$len - $j*4}] 700
            set px [expr {$x + $j * 50}]
            set lc [finShade [finPal ground $t] $px 680]
            $c itemconfigure shad$k$j -fill [mix $lc [finShade [finPal ground $t] $px 680 $n] [expr {0.8 * $a}]]
        }
    }
    # The lamplighter, with a shadow away from the brightest lamp near him.
    mascotAt $c fm $mx $gy $s 1 $walking $lift
    set best 0.0; set bx $mx
    for {set k 0} {$k < $::lampN} {incr k} {
        set dx [expr {$mx - [lampX $k]}]
        set i [expr {$::finA($k) / (1.0 + $dx*$dx / 40000.0)}]
        if {$i > $best} { set best $i; set bx [lampX $k] }
    }
    set dir [expr {$mx < $bx ? -1 : 1}]
    set len [expr {20 + 90 * min(1.0, $best)}]
    set w [expr {6.5 * $s}]
    $c coords mshad [expr {$mx - $w}] $gy [expr {$mx + $w}] $gy [expr {$mx + $dir*$len + $w}] [expr {$gy + 26}] [expr {$mx + $dir*$len - $w}] [expr {$gy + 26}]
    $c itemconfigure mshad -fill [mix [finShade [finPal ground $t] $mx [expr {$gy + 12}]] #000000 [expr {0.25 + 0.35 * min(1.0, $best)}]]
    $c raise fm
    if {1} {
        set t3 [ease [seg $now [expr {$drop + 2500}] [expr {$drop + 4000}]]]
        $c itemconfigure endT -fill [mix [finPal sky1 1.0] #fff4e0 $lit]
        $c itemconfigure endZ -fill [mix [finPal sky1 1.0] #ffd27a $lit]
        $c itemconfigure endD -fill [mix [finShade [finPal ground $t] 640 704] #a89cc4 [expr {0.7 * $t3}]]
    }
    later 8 [list finaleAnim $c]
}

