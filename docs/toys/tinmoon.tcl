# title: Tin Moon
# widget: ttk::scale
# page: docs/widgets/ttk.md
# pitch: Fly a tin balloon over a small moon. You steer only with height: each layer of the sky has its own wind, and the ttk::scale is your burner.
# order: 3

# Tin Moon. The ttk::scale on the right is the burner. More heat makes
# the balloon rise, slowly, as warm air does. You cannot steer left or
# right: each layer of the sky has a wind, and the streaks show its way.
# Climb or sink into the wind that you need, and land softly on the
# lit pad. The ttk::progressbar is the fuel. Moon motes on the way are
# extra points. Up and Down move the scale, or drag it.
#
# The skies. After the five skies made by hand, the list has the skies
# of a generator (`skies`), each with the plan of a bot that lands it.
# The title gives Continue and the picker of all skies. A sky opens when
# one of the three before it is done.
#
# Touch. The game reads its canvas itself (toy(direct) tells the host
# that it needs no touch buttons). A drag up or down anywhere on the sky
# moves the burner: 110 pixels of drag go from no heat to full heat, and
# the heat stays when the finger lifts. A bar beside the finger shows the
# heat. A tap on the mark "II" at the top right pauses. On the title and
# the end screens, a tap on the left third is Left (or B), on the right
# third Right, and in the middle A.

array set toy {sfx {} music title save {} calm 0 direct 1 orient landscape}
if {![info exists toy(touch)]} { set toy(touch) 0 }
set toy(help) "Drag up on the sky for more heat, down for less."
proc sfx {name} { lappend ::toy(sfx) $name }
set VW 420; set VH 236

# The levels: the width of the world, the winds of the layers from the
# top {top bottom speed}, the ground {x y ...}, the start, the pad
# {x0 x1 y}, the motes {x y}, and the fuel.
set levels {
    {"Drift" 900 {{0 236 1.1}}
        {0 200 160 200 260 190 420 205 600 196 700 200 900 200} {80 200} {700 780 200} {{300 140} {460 120} {560 150}} 100}
    {"Two Winds" 1100 {{0 110 1.6} {110 236 -0.6}}
        {0 205 180 205 300 170 380 200 560 186 760 200 880 200 1100 205} {90 205} {880 960 200} {{260 80} {520 60} {700 140}} 100}
    {"Back Home" 1000 {{0 90 -1.4} {90 160 0.0} {160 236 1.2}}
        {0 200 120 200 240 180 420 200 640 192 800 200 1000 200} {700 200} {120 200 200} {{560 60} {380 120} {240 70}} 90}
    {"Spires" 1300 {{0 80 1.8} {80 170 0.4} {170 236 -0.5}}
        {0 205 150 205 260 205 300 120 330 205 520 205 560 100 600 205 820 205 860 130 890 205 1060 205 1300 205} {80 205} {1100 1180 205} {{300 70} {560 50} {870 80} {700 180}} 90}
    {"Long Night" 1600 {{0 70 -1.0} {70 140 1.6} {140 236 -0.4}}
        {0 205 200 205 330 160 420 205 640 190 720 120 780 205 1000 205 1080 150 1150 205 1400 205 1600 205} {100 205} {1420 1500 205} {{420 100} {720 60} {1000 120} {1300 50} {560 160}} 85}
}

set ink(sky0) #0d1726; set ink(sky1) #1a2c47; set ink(sky2) #2a4266; set ink(moon) #f3e6c0
set ink(ground) #1b2333; set ink(ridge) #33415c; set ink(text) #f1ead8; set ink(dim) #8fa3bf
set ink(env1) #f2a541; set ink(env2) #f6e7c8; set ink(basket) #8a5a2b; set ink(pad) #6fd3a8; set ink(mote) #b9f0ff

ztk::style add {
    TScale::trough { background-color: #22324d; }
    TScale::slider { background-color: #f2a541; }
    TProgressbar::trough { background-color: #22324d; }
    TProgressbar::bar { background-color: #6fd3a8; }
}
. configure -background $ink(sky0)
canvas .c -width $VW -height $VH -background $ink(sky0) -highlightthickness 0
frame .side -background $ink(sky0)
label .side.heatT -text HEAT -background $ink(sky0) -foreground $ink(dim) -font {TkFixedFont 8 bold}
ttk::scale .side.heat -orient vertical -from 1 -to 0 -variable heat -length 150
label .side.fuelT -text FUEL -background $ink(sky0) -foreground $ink(dim) -font {TkFixedFont 8 bold}
ttk::progressbar .fuel -orient horizontal -maximum 100 -variable fuel -length $VW
grid .c -row 0 -column 0 -padx {6 4} -pady {6 2}
grid .side -row 0 -column 1 -rowspan 2 -sticky ns -pady 6
grid .fuel -row 1 -column 0 -sticky ew -padx {6 4} -pady {0 6}
pack .side.heatT -pady {4 2}
pack .side.heat -fill y -expand 1
label .side.score -background $ink(sky0) -foreground $ink(text) -font {TkFixedFont 9 bold} -text ""
pack .side.score -pady 4
set heat 0.45; set fuel 100

array set g {state title level 0 pick 0 unlocked 1 frames 0 shake 0 cam 0 hold 0 motes 0 layer -1 t 0 paused 0}
array set best {}
array set b {x 80 y 180 vx 0 vy 0 temp 0.45 sway 0 swayV 0 landed 1}
set parts {}

proc toy_restore {data} {
    global g best
    if {[catch {dict get $data unlocked} u]} return
    set g(unlocked) [expr {max(1, $u)}]
    if {![catch {dict get $data best} v]} { array set best $v }
    if {![catch {dict get $data skies} v]} { catch { array set ::sbest $v } }
    title
}
proc save {} { set ::toy(save) [list unlocked $::g(unlocked) best [array get ::best] skies [array get ::sbest]] }

proc toy_input {key state} {
    global g
    set on [expr {$state eq "press"}]
    if {$g(paused)} { if {$on} { unpause }; return }
    switch $g(state) {
        title {
            if {!$on} return
            switch $key {
                left - right { set g(pick) [expr {$g(pick) eq "continue" ? "levels" : "continue"}]; sfx move; title }
                a - start - up { sfx start; if {$g(pick) eq "levels"} { picker [continueAt] } else { start [continueAt] } }
            }
        }
        play {
            # Up and Down hold the scale: it moves while the key is down.
            if {$key in {up a}} { set g(hold) [expr {$on ? 1 : 0}] }
            if {$key in {down b}} { set g(hold) [expr {$on ? -1 : 0}] }
            if {$key eq "start" && $on} { start $g(level) }
        }
        pick {
            if {!$on} return
            switch $key { left { pickMove -1 } right { pickMove 1 } up { pickMove -5 } down { pickMove 5 } a - start { pickPlay $g(sel) } b { title } }
        }
        landed - crashed {
            if {$on && $key in {a start}} {
                if {$g(state) eq "crashed"} { start $g(level) } \
                elseif {$g(level) + 1 < [count] && [isOpen [expr {$g(level) + 1}]]} { sfx start; start [expr {$g(level) + 1}] } \
                else { start [continueAt] }
            } elseif {$on && $key eq "b"} { start $g(level) }
        }
    }
}

# A part of the level in flight, ::cur: the name, the width, the winds,
# the ground, the start, the pad, the motes, or the fuel.
set cur [lindex $levels 0]
set mods {}
proc level {what} {
    set k [lsearch {name width winds ground start pad motes fuel} $what]
    lindex $::cur $k
}

# The height of the ground at x, from the points of the level.
proc groundY {x} {
    set pts [level ground]
    foreach {x0 y0} [lrange $pts 0 end-2] {x1 y1} [lrange $pts 2 end] {
        if {$x1 eq ""} break
        if {$x >= $x0 && $x <= $x1} { return [expr {$y0 + ($y1 - $y0) * ($x - $x0) / double($x1 - $x0)}] }
    }
    return [lindex $pts end]
}
# The wind at a height: the layers blend over 14 pixels.
proc wind {y} {
    set w 0.0
    foreach l [level winds] {
        lassign $l top bot speed
        if {$y >= $top && $y < $bot} { set w $speed }
    }
    # With the modifier gusts, the wind turns back for 3 s of each 8 s.
    if {"gusts" in $::mods && $::g(frames) % 480 >= 300} { set w [expr {-0.6 * $w}] }
    return $w
}

proc world {} {
    global ink VW VH g
    .c delete all
    set W [level width]
    .c configure -scrollregion [list 0 0 $W $VH]
    # The sky: bands, stars, and the moon, which move with the camera.
    for {set k 0} {$k < 12} {incr k} {
        set t [expr {$k / 11.0}]
        .c create rectangle -40 [expr {$k * 20}] [expr {$VW + 40}] [expr {($k + 1) * 20}] -width 0 -fill [mixc $ink(sky0) $ink(sky2) $t] -tags sky
    }
    for {set k 0} {$k < 40} {incr k} {
        set x [expr {($k * 97) % $VW}]; set y [expr {($k * 53) % 150}]
        .c create rectangle $x $y [expr {$x + 1 + $k % 2}] [expr {$y + 1 + $k % 2}] -width 0 -fill [expr {$k % 3 ? "#7f93b8" : "#dfe8ff"}] -tags sky
    }
    .c create oval 300 18 352 70 -width 0 -fill $ink(moon) -tags sky
    .c create oval 312 30 322 40 -width 0 -fill #e2d3a8 -tags sky
    .c create oval 330 46 340 54 -width 0 -fill #e2d3a8 -tags sky
    # The far hills at half speed.
    set pts {}; for {set x 0} {$x <= $W / 2 + $VW} {incr x 30} { lappend pts $x [expr {175 + 18 * sin($x / 47.0) + 10 * sin($x / 13.0)}] }
    .c create polygon 0 $VH {*}$pts [expr {$W / 2 + $VW}] $VH -width 0 -fill #16213a -tags far
    # The layers of wind: a faint line at each border, and an arrow.
    foreach l [level winds] {
        lassign $l top bot speed
        if {$top > 0} { .c create line 0 $top $W $top -fill #243756 -dash {4 6} -tags layer }
        set mid [expr {($top + $bot) / 2}]
        for {set x 60} {$x < $W} {incr x 240} {
            set a [expr {$speed > 0.05 ? "▶" : $speed < -0.05 ? "◀" : "●"}]
            .c create text $x $mid -text $a -fill #2f4770 -font {TkFixedFont 9 bold} -tags layer
        }
    }
    .c create polygon 0 $VH {*}[level ground] $W $VH -width 0 -fill $ink(ground) -tags ground
    .c create line {*}[level ground] -fill $ink(ridge) -width 2 -tags ground
    lassign [level pad] x0 x1 y
    .c create rectangle $x0 [expr {$y - 4}] $x1 $y -width 0 -fill $ink(pad) -tags pad
    .c create rectangle [expr {$x0 + 4}] [expr {$y - 12}] [expr {$x0 + 6}] [expr {$y - 4}] -width 0 -fill $ink(pad) -tags pad
    .c create rectangle [expr {$x1 - 6}] [expr {$y - 12}] [expr {$x1 - 4}] [expr {$y - 4}] -width 0 -fill $ink(pad) -tags pad
    .c create oval [expr {$x0 + 2}] [expr {$y - 17}] [expr {$x0 + 8}] [expr {$y - 11}] -width 0 -fill #c8ffe6 -tags "pad padlight"
    .c create oval [expr {$x1 - 8}] [expr {$y - 17}] [expr {$x1 - 2}] [expr {$y - 11}] -width 0 -fill #c8ffe6 -tags "pad padlight"
    set k 0
    foreach m [level motes] {
        lassign $m x y
        .c create oval [expr {$x - 7}] [expr {$y - 7}] [expr {$x + 7}] [expr {$y + 7}] -width 0 -fill #1f3a55 -tags "mote m$k"
        .c create oval [expr {$x - 3}] [expr {$y - 3}] [expr {$x + 3}] [expr {$y + 3}] -width 0 -fill $ink(mote) -tags "mote m$k"
        incr k
    }
    # The wind streaks: short lines that move with the wind of their layer.
    for {set k 0} {$k < 26} {incr k} { .c create line 0 0 1 1 -fill #4c6a96 -width 1 -tags "streak s$k" }
    # The balloon: the envelope in two stripes, ropes, a basket, a flame.
    .c create oval 0 0 1 1 -width 0 -fill $ink(env1) -tags "bal benv"
    .c create polygon 0 0 1 1 2 2 -width 0 -fill $ink(env2) -tags "bal bstripe"
    .c create polygon 0 0 1 1 2 2 -width 0 -fill $ink(env1) -tags "bal bneck"
    .c create line 0 0 1 1 -fill #c9b48a -tags "bal brope1"
    .c create line 0 0 1 1 -fill #c9b48a -tags "bal brope2"
    .c create rectangle 0 0 1 1 -width 0 -fill $ink(basket) -tags "bal bbasket"
    .c create oval 0 0 1 1 -width 0 -fill #ffcf5c -state hidden -tags "bal bflame"
    for {set k 0} {$k < 18} {incr k} { .c create rectangle -9 -9 -8 -8 -width 0 -fill #ffcf5c -tags "part p$k" }
    set g(motes) 0
    set g(skyX) 0; set g(msgX) 0
}
proc mixc {a b t} {
    scan $a #%2x%2x%2x r1 g1 b1; scan $b #%2x%2x%2x r2 g2 b2
    format #%02x%02x%02x [expr {int($r1 + ($r2 - $r1) * $t)}] [expr {int($g1 + ($g2 - $g1) * $t)}] [expr {int($b1 + ($b2 - $b1) * $t)}]
}

proc start {n} {
    global g b heat fuel toy streaks cur mods got
    array set g [list state play level $n frames 0 shake 0 hold 0 layer -1 cam 0]
    set toy(music) play
    lassign [levelData $n] cur mods theme
    useTheme $theme
    array unset got
    world
    lassign [level start] x y
    array set b [list x $x y [expr {$y - 1}] vx 0 vy 0 temp 0.3 sway 0 swayV 0 landed 1]
    set heat 0.3; set fuel [level fuel]
    set streaks {}
    for {set k 0} {$k < 26} {incr k} { lappend streaks [list [expr {rand() * $::VW}] [expr {10 + rand() * 190}]] }
    .side.score configure -text "[expr {$n + 1}]/5"
    say [level name] [expr {$toy(touch) ? "Drag up: more heat. Land on the green pad." : "Up: more heat. Land on the green pad."}]
    pauseMark
}

proc say {a b2} {
    global VW
    .c delete msg
    if {$a eq "" && $b2 eq ""} return
    set x [expr {([info exists ::g(skyX)] ? $::g(skyX) : 0) + $VW / 2}]
    .c create rectangle [expr {$x - 150}] 74 [expr {$x + 150}] 136 -width 1 -outline #2f4770 -fill $::ink(sky0) -tags msg
    .c create text $x 94 -text $a -fill $::ink(text) -font {TkFixedFont 15 bold} -tags msg
    .c create text $x 120 -text $b2 -fill $::ink(dim) -font {TkFixedFont 9 bold} -tags msg
    set ::g(msgT) 180
}

proc burst {x y n color {vy 0}} {
    global parts
    for {set k 0} {$k < $n} {incr k} {
        set a [expr {rand() * 6.283}]; set s [expr {0.4 + rand() * 1.4}]
        lappend parts [list $x $y [expr {cos($a) * $s}] [expr {sin($a) * $s + $vy}] [expr {18 + int(rand() * 16)}] $color]
    }
    set parts [lrange $parts end-17 end]
}

proc tick {} {
    global g
    after 16 tick
    if {$g(paused)} return
    incr g(frames)
    if {$g(state) eq "title"} { titleTick; draw; return }
    if {$g(state) eq "play"} { step }
    draw
}

proc step {} {
    global g b heat fuel VW VH
    # The keys move the scale; the scale sets the burner.
    if {$g(hold)} { set heat [expr {max(0.0, min(1.0, $heat + $g(hold) * 0.025))}] }
    foreach e [fly] {
        switch [lindex $e 0] {
            burn { sfx burn; burst $b(x) [expr {$b(y) - 22}] 1 #ffcf5c -0.6 }
            gust { sfx gust }
            touch { sfx land; burst $b(x) $b(y) 6 #8fa3bf; if {[lindex $e 1] > 0.8} { set g(shake) 4 } }
            mote {
                set k [lindex $e 1]
                .c itemconfigure m$k -state hidden
                sfx pickup; burst {*}[lindex [level motes] $k] 10 #b9f0ff
            }
            crash { crash; return }
            pad { landed; return }
            short { say "Each mote first" "Take each mote, then land." }
        }
    }
    # The camera follows the balloon, a third of the view ahead of it.
    set W [level width]
    set want [expr {max(0, min($W - $VW, $b(x) - $VW / 2 + $b(vx) * 40))}]
    set g(cam) [expr {$g(cam) + ($want - $g(cam)) * 0.08}]
    if {[info exists g(msgT)] && $g(msgT) > 0 && [incr g(msgT) -1] == 0} { say "" "" }
}

# One frame of the flight: the burner, the lift, the wind, the ground,
# and the motes, on b, heat, fuel, g(frames), g(layer), g(motes), and
# got. It has no other effect, so the bot of the solver runs it too.
# Gives the events of the frame: burn, gust, touch, mote, crash, pad,
# and short (the pad before each mote, with the modifier motes).
proc fly {} {
    global g b heat fuel got mods
    set ev {}
    if {$fuel <= 0} { set heat 0 }
    # Warm air follows the burner with a lag: the balloon is slow to answer.
    set b(temp) [expr {$b(temp) + ($heat - $b(temp)) * 0.025}]
    set lift [expr {($b(temp) - 0.42) * ("heavy" in $mods ? 0.075 : 0.09)}]
    set b(vy) [expr {($b(vy) - $lift + 0.0) * 0.985}]
    set b(vy) [expr {max(-1.6, min(2.2, $b(vy)))}]
    set fuel [expr {max(0, $fuel - $heat * 0.045)}]
    if {$heat > 0.55 && $g(frames) % 9 == 0} { lappend ev burn }
    # The wind of the layer moves the balloon; it takes a moment to change.
    set w [wind $b(y)]
    set ax [expr {($w - $b(vx)) * 0.03}]
    if {$b(landed)} { set ax [expr {-$b(vx) * 0.3}] }
    set b(vx) [expr {$b(vx) + $ax}]
    # The basket swings when the balloon speeds up.
    set b(swayV) [expr {($b(swayV) - $ax * 2.2 - $b(sway) * 0.04) * 0.96}]
    set b(sway) [expr {$b(sway) + $b(swayV)}]
    set layer [lsearch -exact [lmap l [level winds] {expr {$b(y) >= [lindex $l 0] && $b(y) < [lindex $l 1]}}] 1]
    if {$layer != $g(layer)} { if {$g(layer) >= 0} { lappend ev gust }; set g(layer) $layer }
    set b(x) [expr {$b(x) + $b(vx)}]
    set b(y) [expr {$b(y) + $b(vy)}]
    set W [level width]
    if {$b(x) < 14} { set b(x) 14; set b(vx) 0 }
    if {$b(x) > $W - 14} { set b(x) [expr {$W - 14}]; set b(vx) 0 }
    # The envelope stays in the view: the sky has a ceiling.
    if {$b(y) < 72} { set b(y) 72; set b(vy) [expr {max(0, $b(vy))}] }
    # The ground: a soft touch lands, a fast one crashes.
    set gy [groundY $b(x)]
    if {$b(y) >= $gy} {
        # A wall of the ground, such as a spire, is a crash too.
        if {$b(vy) > 1.5 || abs($b(sway)) > 12 || $b(y) - $gy > 6} { set b(y) $gy; lappend ev crash; return $ev }
        set b(y) $gy
        if {!$b(landed) && $b(vy) > 0.3} { lappend ev [list touch $b(vy)] }
        set b(vy) 0
        set was $b(landed)
        set b(landed) 1
        lassign [level pad] x0 x1 py
        if {$b(x) > $x0 + 4 && $b(x) < $x1 - 4 && abs($gy - $py) < 3 && $g(frames) > 60} {
            # With the modifier motes, the pad counts after each mote.
            if {"motes" in $mods && $g(motes) < [llength [level motes]]} {
                if {!$was} { lappend ev short }
            } else { lappend ev pad; return $ev }
        }
    } elseif {$b(y) < $gy - 2} { set b(landed) 0 }
    # The motes.
    set k 0
    foreach m [level motes] {
        lassign $m mx my
        if {![info exists got($k)] && hypot($mx - $b(x), $my - ($b(y) - 24)) < 18} {
            set got($k) 1
            incr g(motes); lappend ev [list mote $k]
        }
        incr k
    }
    return $ev
}

proc crash {} {
    global g b toy
    set g(state) crashed; set toy(music) ""
    sfx crash; set g(shake) 12
    burst $b(x) [expr {$b(y) - 20}] 18 #f2a541
    say "Too fast" "Touch down slowly.  [expr {$toy(touch) ? "Tap: try again" : "A: try again"}]"
}
proc landed {} {
    global g b fuel best toy
    set n $g(level)
    set score [expr {int($fuel) * 10 + $g(motes) * 250}]
    # The stars of a sky: one for the landing, one for 40 percent of the
    # fuel, one for each mote.
    set s [expr {1 + ($fuel >= 0.4 * [level fuel]) + ($g(motes) == [llength [level motes]])}]
    if {$n < [llength $::levels]} {
        set new [expr {![info exists best($n)] || $score > $best($n)}]
        if {$new} { set best($n) $score }
        set top $best($n)
    } else {
        set new [expr {![info exists ::sbest($n)] || $score > [lindex $::sbest($n) 0]}]
        if {$new} { set ::sbest($n) [list $score [expr {max($s, [info exists ::sbest($n)] ? [lindex $::sbest($n) 1] : 0)}]] }
        set top [lindex $::sbest($n) 0]
    }
    set g(unlocked) [expr {max($g(unlocked), $n + 2)}]
    save
    set g(state) landed; set toy(music) ""; sfx win
    burst $b(x) [expr {$b(y) - 30}] 16 #6fd3a8
    say "Delivered: $score" "Stars $s/3. [expr {$new ? "New best" : "Best $top"}].  [expr {$toy(touch) ? "Tap: next   Left side: again" : "A: next   B: again"}]"
}

proc draw {} {
    global g b parts VW streaks heat
    set ox 0; set oy 0
    if {$g(shake) > 0} { if {!$::toy(calm)} { set ox [expr {(rand() - 0.5) * $g(shake)}]; set oy [expr {(rand() - 0.5) * $g(shake)}] }; incr g(shake) -1 }
    set W [level width]
    set cam [expr {$g(cam) + $ox}]
    # The left edge of the view, as xview sets it from the fraction.
    set cx [expr {max(0.0, min($W - $VW, $cam))}]
    .c xview moveto [expr {$cx / double($W)}]
    # The sky stays; the far hills move at half the speed.
    set d [expr {$cx - $g(skyX)}]
    .c move sky $d 0
    .c move far [expr {$d * 0.5}] 0
    set g(skyX) $cx
    .c move msg [expr {$cx - [expr {[info exists g(msgX)] ? $g(msgX) : $cx}]}] 0
    .c move pausemark [expr {$cx - [expr {[info exists g(msgX)] ? $g(msgX) : $cx}]}] 0
    set g(msgX) $cx
    # The streaks of wind.
    set out {}; set k 0
    foreach s $streaks {
        lassign $s sx sy
        set sx [expr {$sx + [wind $sy] * 1.6}]
        if {$sx > $VW + 20} { set sx -20 } elseif {$sx < -20} { set sx [expr {$VW + 20}] }
        set len [expr {abs([wind $sy]) * 9}]
        .c coords s$k [expr {$cx + $sx}] $sy [expr {$cx + $sx + ($len < 1 ? 1 : $len)}] $sy
        lappend out [list $sx $sy]; incr k
    }
    set streaks $out
    # The balloon.
    set x $b(x); set y [expr {$b(y) + $oy}]
    set top [expr {$y - 62}]
    set inflate [expr {$g(state) eq "crashed" ? 0.6 : 1.0}]
    set r [expr {19 * $inflate}]
    .c coords benv [expr {$x - $r}] $top [expr {$x + $r}] [expr {$top + 2 * $r + 4}]
    .c coords bstripe [expr {$x - 5}] [expr {$top + 1}] [expr {$x + 5}] [expr {$top + 1}] [expr {$x + 4}] [expr {$top + 2 * $r + 3}] [expr {$x - 4}] [expr {$top + 2 * $r + 3}]
    set nb [expr {$top + 2 * $r + 2}]
    .c coords bneck [expr {$x - 9}] [expr {$nb - 4}] [expr {$x + 9}] [expr {$nb - 4}] [expr {$x + 4}] [expr {$nb + 6}] [expr {$x - 4}] [expr {$nb + 6}]
    set bx [expr {$x + $b(sway)}]; set by [expr {$y - 9}]
    .c coords brope1 [expr {$x - 4}] [expr {$nb + 6}] [expr {$bx - 5}] $by
    .c coords brope2 [expr {$x + 4}] [expr {$nb + 6}] [expr {$bx + 5}] $by
    .c coords bbasket [expr {$bx - 6}] $by [expr {$bx + 6}] [expr {$y - 1}]
    set fl [expr {$heat * 6 + sin($g(frames) * 0.6) * 1.2}]
    if {$g(state) eq "play" && $heat > 0.05} {
        .c itemconfigure bflame -state normal
        .c coords bflame [expr {$x - 2.5}] [expr {$nb + 6 - $fl}] [expr {$x + 2.5}] [expr {$nb + 8}]
    } else { .c itemconfigure bflame -state hidden }
    set keep {}; set k 0
    foreach p $parts {
        lassign $p px py vx vy life color
        if {[incr life -1] <= 0 || $k >= 18} continue
        set px [expr {$px + $vx}]; set py [expr {$py + $vy}]; set vy [expr {$vy + 0.03}]
        .c coords p$k $px $py [expr {$px + 2}] [expr {$py + 2}]
        .c itemconfigure p$k -fill $color
        lappend keep [list $px $py $vx $vy $life $color]; incr k
    }
    for {} {$k < 18} {incr k} { .c coords p$k -9 -9 -8 -8 }
    set parts $keep
    weatherTick
    if {$g(frames) % 30 == 0} { .c itemconfigure padlight -fill [expr {$g(frames) % 60 ? "#c8ffe6" : "#3c8a6a"}] }
    if {$g(state) ne "title"} { .side.score configure -text "● $g(motes)" }
}

proc titleTick {} {
    global g b
    set b(x) [expr {290 + 60 * sin($g(frames) * 0.01)}]
    set b(y) [expr {176 + 8 * sin($g(frames) * 0.03)}]
    set b(sway) [expr {3 * sin($g(frames) * 0.05)}]
    set ::heat [expr {0.5 + 0.3 * sin($g(frames) * 0.03)}]
    if {$g(frames) % 40 == 0} { .c itemconfigure blink -state [expr {$g(frames) % 80 ? "hidden" : "normal"}] }
}

# Touch and the pointer: a drag moves the burner, and a press and a
# release with no drag is a tap.
array set ptr {x 0 y 0 heat 0 dragged 0 down 0}
proc ptrPress {x y} {
    global ptr heat
    array set ptr [list x $x y $y heat $heat dragged 0 down 1]
}
proc ptrMove {x y} {
    global ptr g heat
    if {!$ptr(down) || $g(state) ne "play" || $g(paused)} return
    if {!$ptr(dragged) && abs($y - $ptr(y)) < 8} return
    set ptr(dragged) 1
    set heat [expr {max(0.0, min(1.0, $ptr(heat) + ($ptr(y) - $y) / 110.0))}]
    gauge $x
}
proc ptrRelease {x y} {
    global ptr
    if {!$ptr(down)} return
    set ptr(down) 0
    .c delete gauge
    if {!$ptr(dragged) && hypot($x - $ptr(x), $y - $ptr(y)) < 12} { tap $x $y }
}
bind .c <ButtonPress-1> {ptrPress %x %y}
bind .c <B1-Motion> {ptrMove %x %y}
bind .c <ButtonRelease-1> {ptrRelease %x %y}

# The bar of the heat beside the finger, at x in the view.
proc gauge {x} {
    global heat
    .c delete gauge
    set cx [expr {[.c canvasx 0] + min(max($x - 34, 12), $::VW - 12)}]
    .c create rectangle [expr {$cx - 5}] 40 [expr {$cx + 5}] 200 -outline #f1ead8 -width 1 -fill #0d1726 -tags gauge
    .c create rectangle [expr {$cx - 4}] [expr {200 - 159 * $heat}] [expr {$cx + 4}] 199 -width 0 -fill #f2a541 -tags gauge
}

# The mark of the pause at the top right of the view.
proc pauseMark {} {
    .c delete pausemark
    if {!$::toy(touch)} return
    set x [expr {$::g(skyX) + $::VW - 22}]
    .c create rectangle $x 8 [expr {$x + 4}] 22 -width 0 -fill #8fa3bf -tags pausemark
    .c create rectangle [expr {$x + 8}] 8 [expr {$x + 12}] 22 -width 0 -fill #8fa3bf -tags pausemark
}

proc tap {x y} {
    global g VW
    set third [expr {$x < $VW / 3.0 ? "left" : $x > $VW * 2 / 3.0 ? "right" : "middle"}]
    if {$g(paused)} { unpause; return }
    switch $g(state) {
        title { toy_input [dict get {left left right right middle a} $third] press }
        pick { pickTap $x $y }
        play { if {$x > $VW - 60 && $y < 40} { pause } }
        landed { toy_input [expr {$third eq "left" ? "b" : "a"}] press }
        crashed { toy_input a press }
    }
}
proc pause {} {
    global g VW
    set g(paused) 1
    set x [expr {[.c canvasx 0] + $VW / 2}]
    .c create rectangle [expr {$x - 150}] 74 [expr {$x + 150}] 136 -width 1 -outline #2f4770 -fill #0d1726 -tags pausebox
    .c create text $x 98 -text "Paused" -fill #f1ead8 -font {TkFixedFont 15 bold} -tags pausebox
    .c create text $x 122 -text "Tap to fly on" -fill #8fa3bf -font {TkFixedFont 9 bold} -tags pausebox
}
proc unpause {} {
    set ::g(paused) 0
    .c delete pausebox
}

# A host can set toy(touch) after the game starts: the texts change.
trace add variable toy(touch) write {apply {{args} { if {$::g(state) eq "title"} title }}}


# ---------------------------------------------------------------------
# The generator of skies. A level is a seed, a style, and modifiers.
# `gen::sky` makes the level from a stream of random numbers of the
# seed: the width, the layers of wind, the ground, the start, the pad,
# the motes, and the fuel. A bot flies each level with the physics of
# the game (`fly`) and proves that it can land on the pad: a plan is a
# list of {height frames} parts, with the height "land" for the last
# part, and the bot moves the burner toward each height no faster than
# the keys do (0.025 a frame). `gen::search` finds a plan with a search
# over the heights of the layers, and the list of the game keeps it, so
# a test flies each plan again.
#
# The styles: plains (low hills), hills, spires (narrow peaks to fly
# over), and canyon (a high ground with the pad low in a valley with
# sloped walls). The
# modifiers: gusts (the wind turns back for a part of each 8 s), heavy
# (less lift), lowfuel (70 of fuel), motes (the pad counts after each
# mote).
# ---------------------------------------------------------------------
namespace eval gen { variable rs 1 }
proc gen::seed {n} { variable rs; set rs [expr {($n * 2654435761 + 12345) % 2147483648}]; if {$rs == 0} { set rs 1 } }
proc gen::rnd {} { variable rs; set rs [expr {($rs * 1103515245 + 12345) % 2147483648}]; expr {$rs / 2147483648.0} }
proc gen::pick {n} { expr {int([rnd] * $n)} }

proc gen::sky {seed style mods} {
    seed $seed
    set W [expr {900 + [pick 5] * 150}]
    set dir [expr {[rnd] < 0.5 ? 1 : -1}]
    # The layers: from 1 to 3, each with a speed; one of them goes the
    # way of the pad.
    set n [expr {1 + [pick 3]}]
    set cuts [lsort -integer [lrange [list [expr {70 + [pick 40]}] [expr {130 + [pick 40]}]] 0 [expr {$n - 2}]]]
    set tops [concat 0 $cuts]; set bots [concat $cuts 236]
    set winds {}
    set good [pick $n]
    foreach t $tops bo $bots {
        set k [llength $winds]
        set sp [expr {0.4 + [rnd] * 1.3}]
        set sp [expr {$k == $good ? $sp * $dir : ([rnd] < 0.5 ? -$sp * $dir : $sp * $dir * 0.5)}]
        lappend winds [list $t $bo [format %.2f $sp]]
    }
    # The start and the pad, at the two ends.
    set sx [expr {$dir > 0 ? 80 : $W - 80}]
    set px0 [expr {$dir > 0 ? $W - 200 + [pick 60] : 120 + [pick 60]}]
    set px1 [expr {$px0 + 80 - [pick 20]}]
    set base [expr {$style eq "canyon" ? 172 : 200}]
    set amp [dict get {plains 10 hills 30 spires 12 canyon 14} $style]
    set ground {}
    for {set x 0} {$x <= $W} {incr x [expr {60 + [pick 60]}]} {
        set y [expr {$base + int(([rnd] - 0.5) * 2 * $amp)}]
        lappend ground $x $y
    }
    # Spires: narrow peaks between the start and the pad.
    if {$style eq "spires"} {
        set pts {}
        foreach {x y} $ground { lappend pts $x $y }
        for {set k 0} {$k < 2 + [pick 3]} {incr k} {
            set x [expr {min($sx, $px0) + 120 + [pick [expr {abs($px0 - $sx) - 200}]]}]
            lappend pts [expr {$x - 20}] $base $x [expr {90 + [pick 50]}] [expr {$x + 20}] $base
        }
        set ground [flatten [lsort -integer -index 0 [pairs $pts]]]
    }
    # The pad is flat, and low in a canyon; the start is flat.
    set py [expr {$style eq "canyon" ? 205 : $base + 4}]
    set out {}
    foreach {x y} $ground {
        if {$x >= $px0 - 100 && $x <= $px1 + 100} continue
        if {abs($x - $sx) < 50} continue
        lappend out $x $y
    }
    lappend out [expr {$px0 - 30}] $py $px0 $py $px1 $py [expr {$px1 + 30}] $py
    # The walls of a canyon slope down to the pad.
    if {$style eq "canyon"} { lappend out [expr {$px0 - 90}] [expr {($base + $py) / 2}] [expr {$px1 + 90}] [expr {($base + $py) / 2}] }
    set sy [expr {$base + 2}]
    lappend out [expr {$sx - 40}] $sy $sx $sy [expr {$sx + 40}] $sy
    set ground [flatten [lsort -integer -index 0 [pairs $out]]]
    # Ends at 0 and at the width.
    if {[lindex $ground 0] > 0} { set ground [concat 0 [lindex $ground 1] $ground] }
    if {[lindex $ground end-1] < $W} { lappend ground $W [lindex $ground end] }
    set motes {}
    for {set k 0} {$k < 3 + [pick 3]} {incr k} {
        set x [expr {min($sx, $px0) + 80 + [pick [expr {max(40, abs($px0 - $sx) - 80)}]]}]
        lappend motes [list $x [expr {50 + [pick 100]}]]
    }
    set fuel [expr {"lowfuel" in $mods ? 70 : 100}]
    list "" $W $winds $ground [list $sx $sy] [list $px0 $px1 $py] $motes $fuel
}
proc gen::pairs {l} { set o {}; foreach {a b} $l { lappend o [list $a $b] }; return $o }
proc gen::flatten {l} { set o {}; foreach p $l { lappend o {*}$p }; return $o }

# The bot: one frame toward a height (or "land"), with the burner moved
# by at most 0.025, as a held key moves it.
proc gen::steer {target} {
    global b heat
    set gy [groundY $b(x)]
    if {$target eq "land"} {
        set want [expr {$gy - $b(y) > 40 ? 0.7 : 0.3}]
    } else {
        set want [expr {max(-0.8, min(0.8, ($target - $b(y)) * 0.02))}]
    }
    # The temperature that holds the speed, and a lead for the lag of
    # the warm air.
    set t [expr {0.42 + ($b(vy) - $want) * 0.6}]
    set h [expr {$t + ($t - $b(temp)) * 4}]
    set h [expr {max(0.0, min(1.0, $h))}]
    set heat [expr {$heat + max(-0.025, min(0.025, $h - $heat))}]
}
# Flies a plan from the start of the level in ::cur. Gives {result
# frames}: pad, crash, or time (no landing in the frames of the plan).
proc gen::flyPlan {plan} {
    global g b heat fuel got
    startState
    set f 0
    foreach part $plan {
        lassign $part target n
        for {set k 0} {$k < $n} {incr k} {
            incr g(frames); incr f
            steer $target
            set ev [fly]
            if {"crash" in $ev} { return [list crash $f] }
            if {"pad" in $ev} { return [list pad $f] }
        }
    }
    return [list time $f]
}
# The state of the start of a level, as `start` sets it.
proc gen::startState {} {
    global g b heat fuel got
    lassign [level start] x y
    array set b [list x $x y [expr {$y - 1}] vx 0 vy 0 temp 0.3 sway 0 swayV 0 landed 1]
    array unset got
    set heat 0.3; set fuel [level fuel]
    array set g {frames 0 layer -1 motes 0}
}
# The state of a flight, to go on from it: b, the burner, the fuel, the
# motes, and the counters of g.
proc gen::snap {} {
    global b heat fuel got g
    list [array get b] $heat $fuel [array get got] $g(frames) $g(layer) $g(motes)
}
proc gen::resume {st} {
    global b heat fuel got g
    lassign $st bb heat fuel gg g(frames) g(layer) g(motes)
    array set b $bb
    array unset got; array set got $gg
}
# Flies n frames toward a height from the state st: {result state}.
proc gen::part {st target n} {
    global g
    resume $st
    for {set k 0} {$k < $n} {incr k} {
        incr g(frames)
        steer $target
        set ev [fly]
        if {"crash" in $ev} { return [list crash {}] }
        if {"pad" in $ev} { return [list pad {}] }
    }
    list time [snap]
}
# Searches a plan: parts of 60 frames, each toward the middle of a
# layer, and a last part that lands. A beam of 5 plans goes on by the
# distance to the pad; a plan tries a landing when it is within 450
# pixels of the pad.
proc gen::search {{depth 40}} {
    lassign [level pad] x0 x1
    set pc [expr {($x0 + $x1) / 2.0}]
    set heights {}
    foreach l [level winds] { lassign $l t bo; lappend heights [expr {max(84, min(190, ($t + $bo) / 2))}] }
    lappend heights 84
    # With the modifier motes, the heights of the motes too, and the
    # beam goes by the distance to the next mote until each is taken.
    set need [expr {"motes" in $::mods}]
    if {$need} { foreach m [level motes] { lappend heights [expr {max(84, min(190, int([lindex $m 1] + 24)))}] } }
    set heights [lsort -unique $heights]
    startState
    set beam [list [list {} [snap]]]
    for {set d 0} {$d < $depth} {incr d} {
        set next {}
        foreach e $beam {
            lassign $e plan st
            foreach h $heights {
                lassign [part $st $h 60] r ns
                if {$r eq "crash"} continue
                set p [concat $plan [list [list $h 60]]]
                if {$r eq "pad"} { return $p }
                set dist [expr {abs($::b(x) - $pc)}]
                if {$need && $::g(motes) < [llength [level motes]]} {
                    set dist 1e9; set k 0
                    foreach m [level motes] {
                        if {![info exists ::got($k)]} { set dist [expr {min($dist, hypot([lindex $m 0] - $::b(x), [lindex $m 1] + 24 - $::b(y)))}] }
                        incr k
                    }
                    set dist [expr {$dist + 2000 * ([llength [level motes]] - $::g(motes))}]
                } elseif {$dist < 450 && [lindex [part $ns land 700] 0] eq "pad"} { return [concat $p [list [list land 700]]] }
                lappend next [list $dist $p $ns]
            }
        }
        if {![llength $next]} { return none }
        set beam [lmap e [lrange [lsort -real -index 0 $next] 0 4] { lrange $e 1 2 }]
    }
    return none
}

# ---------------------------------------------------------------------
# Colors. `hsl` gives a color from a hue (0 to 360), a saturation, and a
# lightness (0 to 1). `contrast` gives the contrast ratio of two colors
# from their relative luminance (the formula of WCAG 2): 1 for the same
# color, 21 for black on white. A theme of a level must pass the
# contrast rules of its game.
# ---------------------------------------------------------------------
proc hsl {h s l} {
    set h [expr {fmod(fmod($h, 360.0) + 360.0, 360.0) / 60.0}]
    set c [expr {(1 - abs(2 * $l - 1)) * $s}]
    set x [expr {$c * (1 - abs(fmod($h, 2.0) - 1))}]
    set m [expr {$l - $c / 2}]
    lassign [lindex {{0 1 2} {1 0 2} {2 0 1} {2 1 0} {1 2 0} {0 2 1}} [expr {int($h) % 6}]] a b d
    set v [list $c $x 0]
    format #%02x%02x%02x {*}[lmap k [list $a $b $d] { expr {int(round(([lindex $v $k] + $m) * 255))} }]
}
proc luminance {c} {
    scan $c #%2x%2x%2x r g b
    set out 0.0
    foreach v [list $r $g $b] w {0.2126 0.7152 0.0722} {
        set v [expr {$v / 255.0}]
        set v [expr {$v <= 0.03928 ? $v / 12.92 : pow(($v + 0.055) / 1.055, 2.4)}]
        set out [expr {$out + $w * $v}]
    }
    return $out
}
proc contrast {a b} {
    set la [luminance $a]; set lb [luminance $b]
    expr {(max($la, $lb) + 0.05) / (min($la, $lb) + 0.05)}
}

# ---------------------------------------------------------------------
# The list of skies. `skies` has the skies of the generator that ship
# with the game, from easy to hard: {name seed style mods theme plan}.
# The plan is the flight of the bot, and tests/toys.sh flies each plan
# again. tools/toys-curate.tcl made the list.
# ---------------------------------------------------------------------
set modName {gusts "Gusts" heavy "Heavy cargo" lowfuel "Low fuel" motes "Every mote"}
set skies {
    {{Glacier Plains 1} 833 plains {} 220006 {{117 60} {117 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {land 700}}}
    {{Glacier Plains 2} 1446 plains {} 220006 {{159 60} {159 60} {159 60} {159 60} {159 60} {159 60} {159 60} {159 60} {159 60} {84 60} {159 60} {84 60} {land 700}}}
    {{Glacier Plains 3} 2059 plains {} 220006 {{171 60} {171 60} {171 60} {171 60} {171 60} {84 60} {171 60} {land 700}}}
    {{Ember Hills 1} 643 hills {} 30001 {{118 60} {187 60} {187 60} {118 60} {187 60} {118 60} {187 60} {118 60} {84 60} {land 700}}}
    {{Ember Hills 2} 1869 hills {} 30001 {{169 60} {169 60} {169 60} {169 60} {169 60} {169 60} {169 60} {169 60} {169 60} {169 60} {169 60} {84 60} {land 700}}}
    {{Ember Hills 3} 2482 hills {} 30001 {{118 60} {118 60} {118 60} {118 60} {118 60} {land 700}}}
    {{Iris Spires 1} 873 spires {} 260003 {{117 60} {189 60} {189 60} {189 60} {189 60} {117 60} {117 60} {189 60} {117 60} {189 60} {117 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {land 700}}}
    {{Iris Spires 2} 1486 spires {} 260003 {{155 60} {155 60} {84 60} {155 60} {155 60} {155 60} {155 60} {155 60} {155 60} {155 60} {84 60} {155 60} {155 60} {155 60} {155 60} {155 60} {155 60} {84 60} {84 60} {land 700}}}
    {{Iris Spires 3} 2099 spires {} 260003 {{118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {84 60} {118 60} {118 60} {118 60} {118 60} {84 60} {118 60} {84 60} {land 700}}}
    {{Violet Canyon 1} 913 canyon {} 300001 {{158 60} {158 60} {84 60} {158 60} {158 60} {land 700}}}
    {{Violet Canyon 2} 1526 canyon {} 300001 {{84 60} {170 60} {170 60} {84 60} {170 60} {170 60} {170 60} {84 60} {170 60} {170 60} {84 60} {land 700}}}
    {{Violet Canyon 3} 2139 canyon {} 300001 {{118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {84 60} {land 700}}}
    {{Lagoon Plains 1} 793 plains lowfuel 180008 {{117 60} {117 60} {117 60} {117 60} {117 60} {117 60} {117 60} {117 60} {117 60} {84 60} {land 700}}}
    {{Lagoon Plains 2} 2632 plains lowfuel 180008 {{167 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {167 60} {84 60} {land 700}}}
    {{Moss Hills 1} 1346 hills gusts 120005 {{124 60} {124 60} {124 60} {124 60} {190 60} {190 60} {190 60} {124 60} {124 60} {124 60} {124 60} {124 60} {190 60} {190 60} {124 60} {124 60} {124 60} {124 60} {124 60} {124 60} {190 60} {190 60} {190 60} {124 60} {84 60} {land 700}}}
    {{Moss Hills 2} 4411 hills gusts 120005 {{117 60} {117 60} {117 60} {117 60} {190 60} {190 60} {190 60} {117 60} {117 60} {117 60} {117 60} {117 60} {190 60} {190 60} {190 60} {117 60} {117 60} {117 60} {117 60} {117 60} {190 60} {190 60} {190 60} {117 60} {84 60} {land 700}}}
    {{Moss Hills 3} 6863 hills gusts 120005 {{118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {84 60} {118 60} {84 60} {land 700}}}
    {{Ember Spires 1} 613 spires heavy 12 {{166 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {166 60} {84 60} {land 700}}}
    {{Ember Spires 2} 3065 spires heavy 12 {{124 60} {190 60} {190 60} {190 60} {190 60} {190 60} {124 60} {190 60} {84 60} {84 60} {84 60} {84 60} {124 60} {84 60} {land 700}}}
    {{Pollen Plains 1} 673 plains motes 60003 {{109 60} {109 60} {84 60} {145 60} {170 60} {170 60} {170 60} {170 60} {170 60} {170 60} {170 60} {109 60} {109 60} {land 700}}}
    {{Pollen Plains 2} 3738 plains motes 60003 {{116 60} {84 60} {97 60} {116 60} {84 60} {164 60} {84 60} {116 60} {97 60} {97 60} {97 60} {164 60} {84 60} {116 60} {164 60} {164 60} {land 700}}}
    {{Lagoon Canyon 1} 1426 canyon gusts 200001 {{123 60} {123 60} {123 60} {123 60} {123 60} {84 60} {land 700}}}
    {{Lagoon Canyon 2} 2652 canyon gusts 200001 {{118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {84 60} {land 700}}}
    {{Moss Spires 1} 1316 spires gusts 90004 {{161 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {161 60} {84 60} {161 60} {161 60} {161 60} {84 60} {land 700}}}
    {{Moss Spires 2} 3768 spires gusts 90004 {{130 60} {190 60} {190 60} {190 60} {130 60} {130 60} {130 60} {84 60} {84 60} {84 60} {84 60} {84 60} {130 60} {130 60} {130 60} {84 60} {84 60} {84 60} {84 60} {84 60} {130 60} {130 60} {130 60} {84 60} {130 60} {84 60} {land 700}}}
    {{Mint Canyon 1} 1376 canyon motes 150006 {{101 60} {101 60} {119 60} {119 60} {127 60} {84 60} {land 700}}}
    {{Mint Canyon 2} 6280 canyon motes 150006 {{157 60} {163 60} {163 60} {144 60} {144 60} {144 60} {144 60} {144 60} {163 60} {157 60} {163 60} {157 60} {163 60} {land 700}}}
    {{Iris Hills 1} 858 hills lowfuel 245009 {{127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {127 60} {190 60} {127 60} {land 700}}}
    {{Iris Hills 2} 2697 hills lowfuel 245009 {{156 60} {156 60} {156 60} {156 60} {156 60} {156 60} {156 60} {156 60} {156 60} {156 60} {156 60} {156 60} {156 60} {156 60} {84 60} {land 700}}}
    {{Orchid Spires 1} 3380 spires motes 315008 {{132 60} {84 60} {164 60} {132 60} {132 60} {155 60} {132 60} {164 60} {84 60} {132 60} {164 60} {84 60} {132 60} {155 60} {140 60} {140 60} {140 60} {140 60} {84 60} {84 60} {84 60} {86 60} {132 60} {140 60} {132 60} {132 60} {132 60} {164 60} {132 60} {land 700}}}
    {{Orchid Spires 2} 3993 spires motes 315008 {{104 60} {104 60} {84 60} {134 60} {84 60} {104 60} {134 60} {155 60} {134 60} {134 60} {134 60} {134 60} {134 60} {134 60} {155 60} {149 60} {149 60} {105 60} {134 60} {155 60} {155 60} {104 60} {104 60} {land 700}}}
    {{Pollen Canyon 1} 688 canyon heavy 75009 {{118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {land 700}}}
    {{Pollen Canyon 2} 2527 canyon heavy 75009 {{84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {land 700}}}
    {{Mint Plains 1} 748 plains gusts 135012 {{127 60} {190 60} {190 60} {190 60} {127 60} {84 60} {84 60} {190 60} {190 60} {190 60} {190 60} {127 60} {84 60} {land 700}}}
    {{Mint Plains 2} 1361 plains gusts 135012 {{163 60} {163 60} {163 60} {163 60} {163 60} {163 60} {163 60} {163 60} {163 60} {163 60} {163 60} {163 60} {163 60} {163 60} {163 60} {84 60} {land 700}}}
    {{Rose Hills 1} 958 hills heavy 345009 {{126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {126 60} {84 60} {land 700}}}
    {{Rose Hills 2} 1571 hills heavy 345009 {{171 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {171 60} {84 60} {land 700}}}
    {{Moss Canyon 1} 718 canyon lowfuel 105010 {{84 60} {84 60} {84 60} {170 60} {84 60} {land 700}}}
    {{Moss Canyon 2} 1331 canyon lowfuel 105010 {{118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {84 60} {land 700}}}
    {{Violet Spires 1} 898 spires lowfuel 285006 {{107 60} {185 60} {185 60} {185 60} {107 60} {185 60} {107 60} {84 60} {84 60} {107 60} {107 60} {84 60} {land 700}}}
    {{Violet Spires 2} 1511 spires lowfuel 285006 {{190 60} {133 60} {133 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {133 60} {84 60} {land 700}}}
    {{Orchid Hills 1} 1556 hills {lowfuel heavy} 330002 {{123 60} {188 60} {188 60} {188 60} {123 60} {land 700}}}
    {{Orchid Hills 2} 2169 hills {lowfuel heavy} 330002 {{162 60} {162 60} {162 60} {84 60} {land 700}}}
    {{Violet Hills 1} 883 hills {gusts motes} 270012 {{117 60} {117 60} {165 60} {117 60} {165 60} {165 60} {165 60} {165 60} {165 60} {165 60} {117 60} {165 60} {139 60} {139 60} {139 60} {139 60} {139 60} {139 60} {139 60} {139 60} {139 60} {139 60} {139 60} {139 60} {139 60} {139 60} {117 60} {land 700}}}
    {{Violet Hills 2} 2722 hills {gusts motes} 270012 {{115 60} {115 60} {171 60} {115 60} {153 60} {171 60} {115 60} {153 60} {171 60} {153 60} {153 60} {153 60} {153 60} {153 60} {153 60} {153 60} {153 60} {153 60} {84 60} {153 60} {84 60} {84 60} {153 60} {115 60} {115 60} {115 60} {90 60} {153 60} {153 60} {115 60} {land 700}}}
    {{Ember Plains 1} 628 plains {gusts heavy} 15007 {{118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {118 60} {84 60} {84 60} {land 700}}}
    {{Ember Plains 2} 3080 plains {gusts heavy} 15007 {{171 60} {84 60} {84 60} {84 60} {171 60} {171 60} {84 60} {84 60} {84 60} {84 60} {84 60} {84 60} {171 60} {171 60} {84 60} {171 60} {84 60} {land 700}}}
    {{Jade Canyon 1} 2004 canyon {gusts lowfuel} 165001 {{120 60} {190 60} {190 60} {120 60} {120 60} {120 60} {120 60} {120 60} {120 60} {120 60} {120 60} {190 60} {190 60} {190 60} {190 60} {120 60} {190 60} {190 60} {120 60} {120 60} {190 60} {190 60} {190 60} {120 60} {120 60} {120 60} {120 60} {120 60} {120 60} {84 60} {land 700}}}
    {{Jade Canyon 2} 3230 canyon {gusts lowfuel} 165001 {{157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {157 60} {84 60} {land 700}}}
    {{Glacier Hills 1} 1431 hills {motes lowfuel} 205011 {{101 60} {101 60} {190 60} {101 60} {84 60} {101 60} {190 60} {190 60} {101 60} {land 700}}}
    {{Glacier Hills 2} 7561 hills {motes lowfuel} 205011 {{118 60} {84 60} {130 60} {130 60} {130 60} {130 60} {130 60} {84 60} {118 60} {84 60} {118 60} {91 60} {88 60} {88 60} {88 60} {88 60} {88 60} {88 60} {88 60} {88 60} {88 60} {118 60} {91 60} {land 700}}}
}
array set sbest {}
proc count {} { expr {[llength $::levels] + [llength $::skies]} }
proc skyOf {n} { lindex $::skies [expr {$n - [llength $::levels]}] }
# A level: {cur mods theme}, with cur in the form of `levels`.
proc levelData {n} {
    variable ::lvcache
    if {[info exists lvcache($n)]} { return $lvcache($n) }
    if {$n < [llength $::levels]} { return [set lvcache($n) [list [lindex $::levels $n] {} 0]] }
    lassign [skyOf $n] name seed style mods theme
    set cur [gen::sky $seed $style $mods]
    lset cur 0 $name
    set lvcache($n) [list $cur $mods $theme]
}
proc levelName {n} { lindex [levelData $n] 0 0 }
proc levelMods {n} { lindex [levelData $n] 1 }
proc levelTheme {n} { lindex [levelData $n] 2 }
proc levelIdea {n} {
    if {$n < [llength $::levels]} { return "Made by hand" }
    dict get {plains "Plains" hills "Hills" spires "Spires" canyon "Canyon"} [lindex [skyOf $n] 2]
}
proc done {n} { expr {$n < [llength $::levels] ? [info exists ::best($n)] : [info exists ::sbest($n)]} }
proc stars {n} {
    if {$n < [llength $::levels]} { return [expr {[info exists ::best($n)] ? 3 : 0}] }
    expr {[info exists ::sbest($n)] ? [lindex $::sbest($n) 1] : 0}
}
proc doneCount {} { set k 0; for {set n 0} {$n < [count]} {incr n} { if {[done $n]} { incr k } }; return $k }
proc isOpen {n} {
    if {$n < 3} { return 1 }
    for {set k [expr {$n - 3}]} {$k < $n} {incr k} { if {[done $k]} { return 1 } }
    return 0
}
proc openCount {} { set k 0; for {set n 0} {$n < [count]} {incr n} { if {[isOpen $n]} { incr k } }; return $k }
proc continueAt {} {
    for {set n 0} {$n < [count]} {incr n} { if {[isOpen $n] && ![done $n]} { return $n } }
    return 0
}

# ---------------------------------------------------------------------
# Themes. Theme 0 is the night of the levels made by hand. Each other
# theme has a hue of the sky, a time (night, dusk, or dawn), colors of
# the balloon, and a weather (none, snow, or dust). The rules of
# contrast: the envelope of the balloon and the motes on the sky, the
# pad on the ground, and the text on the sky. A color that fails gets
# lighter until it passes.
# ---------------------------------------------------------------------
array set classic [array get ink]
set classic(weather) none
proc themeInk {seed} {
    variable ::themeCache
    if {[info exists themeCache($seed)]} { return $themeCache($seed) }
    if {$seed == 0} { return [set themeCache(0) [array get ::classic]] }
    set r [expr {($seed * 48271) % 2147483647}]
    set u {}
    for {set k 0} {$k < 5} {incr k} { set r [expr {($r * 48271) % 2147483647}]; lappend u [expr {$r / 2147483647.0}] }
    lassign $u a b c d e
    set h [expr {$a * 360}]
    set tod [lindex {night dusk dawn} [expr {int($b * 3)}]]
    set L [dict get {night 0.08 dusk 0.14 dawn 0.2} $tod]
    set t [dict create sky0 [hsl $h 0.5 $L] sky1 [hsl $h 0.45 [expr {$L + 0.08}]] sky2 [hsl [expr {$h + ($tod eq "dawn" ? 40 : 10)}] 0.45 [expr {$L + 0.17}]] \
        moon [hsl [expr {40 + $c * 30}] 0.6 0.85] ground [hsl [expr {$h + 30}] 0.25 [expr {$L + 0.03}]] ridge [hsl [expr {$h + 30}] 0.25 [expr {$L + 0.2}]] \
        text [hsl $h 0.3 0.94] dim [hsl $h 0.25 0.7] env1 [hsl [expr {$d * 360}] 0.75 0.58] env2 [hsl [expr {$d * 360 + 30}] 0.6 0.88] \
        basket #8a5a2b pad [hsl [expr {$h + 150}] 0.6 0.62] mote [hsl [expr {$h + 180}] 0.7 0.82] \
        weather [lindex {none snow dust} [expr {int($e * 3)}]] tod $tod hue $h]
    foreach {k on want} {env1 sky2 3.0 mote sky2 3.0 pad ground 3.0 dim sky0 4.5 ridge sky2 1.3} {
        for {set i 0} {$i < 20 && [contrast [dict get $t $k] [dict get $t $on]] < $want} {incr i} {
            lassign [rgb2hsl [dict get $t $k]] hh ss ll
            if {$ll >= 0.95} break
            dict set t $k [hsl $hh $ss [expr {$ll + 0.04}]]
        }
    }
    set themeCache($seed) $t
}
proc themeOk {seed} {
    set t [themeInk $seed]
    expr {[contrast [dict get $t env1] [dict get $t sky2]] >= 3 && [contrast [dict get $t mote] [dict get $t sky2]] >= 3 &&
          [contrast [dict get $t pad] [dict get $t ground]] >= 3 && [contrast [dict get $t dim] [dict get $t sky0]] >= 4.5}
}
proc themeName {seed} {
    if {$seed == 0} { return "Classic" }
    set t [themeInk $seed]
    set names {Ember Amber Pollen Moss Mint Jade Lagoon Glacier Iris Violet Orchid Rose}
    return "[lindex $names [expr {int([dict get $t hue] / 30) % 12}]] [string totitle [dict get $t tod]][dict get {none "" snow ", snow" dust ", dust"} [dict get $t weather]]"
}
proc rgb2hsl {c} {
    scan $c #%2x%2x%2x r g b
    set r [expr {$r / 255.0}]; set g [expr {$g / 255.0}]; set b [expr {$b / 255.0}]
    set mx [expr {max($r, $g, $b)}]; set mn [expr {min($r, $g, $b)}]
    set l [expr {($mx + $mn) / 2}]
    if {$mx == $mn} { return [list 0 0 $l] }
    set d [expr {$mx - $mn}]
    set s [expr {$l > 0.5 ? $d / (2 - $mx - $mn) : $d / ($mx + $mn)}]
    if {$mx == $r} { set h [expr {fmod(($g - $b) / $d + 6, 6)}] } elseif {$mx == $g} { set h [expr {($b - $r) / $d + 2}] } else { set h [expr {($r - $g) / $d + 4}] }
    list [expr {$h * 60}] $s $l
}
proc useTheme {seed} {
    global ink
    array set ink [themeInk $seed]
    . configure -background $ink(sky0)
    foreach w {.side .side.heatT .side.fuelT .side.score} { $w configure -background $ink(sky0) }
    .c configure -background $ink(sky0)
}
# The weather: 20 flakes of snow or grains of dust over the view.
proc weatherTick {} {
    global ink g
    if {$ink(weather) eq "none"} return
    if {![llength [.c find withtag wx]]} {
        for {set k 0} {$k < 20} {incr k} {
            set x [expr {$g(skyX) + ($k * 97) % 420}]; set y [expr {($k * 41) % 236}]
            .c create oval $x $y [expr {$x + 2}] [expr {$y + 2}] -width 0 -fill [expr {$ink(weather) eq "snow" ? "#eef3ff" : "#c8a878"}] -tags wx
        }
    }
    set k 0
    foreach id [.c find withtag wx] {
        lassign [.c coords $id] x y
        set dx [expr {[wind $y] * 1.2 + ($ink(weather) eq "snow" ? 0 : 0.6)}]
        set dy [expr {$ink(weather) eq "snow" ? 0.7 : 0.15 * sin(($g(frames) + $k * 13) / 20.0)}]
        set rx [expr {$x - $g(skyX)}]
        if {$y > 236 || $rx < -10 || $rx > 430} { .c move $id [expr {$g(skyX) + fmod($k * 97 + $g(frames), 420) - $x}] [expr {($ink(weather) eq "snow" ? 0 : ($k * 41) % 236) - $y}] } else { .c move $id $dx $dy }
        incr k
    }
}

# The title: the balloon over the first level, and three entries:
# Continue, all levels, and the picker.
proc title {} {
    global g best toy ink VW cur mods
    set g(state) title; set toy(music) title
    set cur [lindex $::levels 0]; set mods {}
    useTheme 0
    set g(level) 0
    world
    array set ::b {x 200 y 150 vx 0 vy 0 sway 0 swayV 0 landed 0}
    set ::streaks {}
    for {set k 0} {$k < 26} {incr k} { lappend ::streaks [list [expr {rand() * $VW}] [expr {10 + rand() * 190}]] }
    set g(cam) 0
    if {$g(pick) ni {continue levels}} { set g(pick) continue }
    .c create text 210 70 -text "TIN MOON" -fill $ink(text) -font {TkFixedFont 26 bold} -tags title
    if {$g(pick) eq "continue"} {
        set n [continueAt]
        set line "Continue: [expr {$n + 1}]. [levelName $n]"; set sub "[doneCount] of [count] flights done"
    } else { set line "All skies"; set sub "[openCount] of [count] open" }
    .c create text 210 104 -text "◀  $line  ▶" -fill $ink(text) -font {TkFixedFont 11 bold} -tags title
    .c create text 210 124 -text $sub -fill $ink(dim) -font {TkFixedFont 9} -tags title
    .c create text 210 222 -text [expr {$toy(touch) ? "Tap here: fly     Tap a side: more" : "A: fly     Left, Right: more"}] -fill $ink(dim) -font {TkFixedFont 9 bold} -tags "title blink"
    .side.score configure -text "[doneCount]/[count]"
}

# The picker: ten cards on a page, each with the ground and the pad of
# its sky, its number, its stars, and the letters of its modifiers.
proc picker {{sel ""}} {
    global g
    set g(state) pick
    if {$sel ne ""} { set g(sel) [expr {max(0, min([count] - 1, $sel))}] }
    useTheme 0
    .c xview moveto 0
    set g(skyX) 0; set g(msgX) 0
    drawPicker
}
proc drawPicker {} {
    global g
    set g(page) [expr {$g(sel) / 10}]
    .c delete all
    .c create rectangle 0 0 420 236 -width 0 -fill #0d1726
    for {set i 0} {$i < 10} {incr i} {
        set n [expr {$g(page) * 10 + $i}]
        if {$n >= [count]} break
        set x0 [expr {4 + ($i % 5) * 83}]; set y0 [expr {4 + ($i / 5) * 92}]
        set open [isOpen $n]
        .c create rectangle $x0 $y0 [expr {$x0 + 79}] [expr {$y0 + 88}] -fill #1a2c47 \
            -outline [expr {$n == $g(sel) ? "#f2a541" : "#2f4770"}] -width [expr {$n == $g(sel) ? 3 : 1}]
        lassign [levelData $n] cur mods theme
        set t [themeInk $theme]
        .c create rectangle [expr {$x0 + 4}] [expr {$y0 + 4}] [expr {$x0 + 75}] [expr {$y0 + 58}] -width 0 -fill [dict get $t sky1]
        set W [lindex $cur 1]; set k [expr {71.0 / $W}]
        set pts [list [expr {$x0 + 4}] [expr {$y0 + 58}]]
        foreach {x y} [lindex $cur 3] { lappend pts [expr {$x0 + 4 + $x * $k}] [expr {$y0 + 4 + $y * 0.229}] }
        lappend pts [expr {$x0 + 75}] [expr {$y0 + 58}]
        .c create polygon {*}$pts -width 0 -fill [dict get $t ridge]
        lassign [lindex $cur 5] p0 p1 py
        .c create rectangle [expr {$x0 + 4 + $p0 * $k}] [expr {$y0 + 2 + $py * 0.229}] [expr {$x0 + 4 + $p1 * $k}] [expr {$y0 + 5 + $py * 0.229}] -width 0 -fill [dict get $t pad]
        lassign [lindex $cur 4] sx sy
        .c create oval [expr {$x0 + 1 + $sx * $k}] [expr {$y0 - 6 + $sy * 0.229}] [expr {$x0 + 7 + $sx * $k}] [expr {$y0 + $sy * 0.229}] -width 0 -fill [dict get $t env1]
        .c create text [expr {$x0 + 6}] [expr {$y0 + 70}] -anchor w -text [expr {$n + 1}] -fill #f1ead8 -font {TkFixedFont 10 bold}
        miniStars .c [expr {$x0 + 77}] [expr {$y0 + 70}] [stars $n]
        .c create text [expr {$x0 + 6}] [expr {$y0 + 82}] -anchor w -text [join [lmap m $mods { string index [dict get $::modName $m] 0 }] " "] -fill #8fa3bf -font {TkFixedFont 8 bold}
        if {!$open} {
            .c create rectangle [expr {$x0 + 4}] [expr {$y0 + 4}] [expr {$x0 + 75}] [expr {$y0 + 18}] -width 0 -fill #1a2c47
            .c create text [expr {$x0 + 40}] [expr {$y0 + 11}] -text "closed" -fill #8fa3bf -font {TkFixedFont 8 bold}
        }
    }
    foreach {x0 x1 text} {4 52 "◀" 368 416 "▶"} {
        .c create rectangle $x0 190 $x1 232 -fill #22324d -outline #2f4770
        .c create text [expr {($x0 + $x1) / 2}] 211 -text $text -fill #f1ead8 -font {TkFixedFont 12 bold}
    }
    set n $g(sel)
    .c create text 210 202 -text "[expr {$n + 1}]. [levelName $n]" -fill #f1ead8 -font {TkFixedFont 10 bold}
    .c create text 210 220 -text "[join [concat [list [levelIdea $n]] [lmap m [levelMods $n] { dict get $::modName $m }]] {, }]   [themeName [levelTheme $n]][expr {[isOpen $n] ? "" : "   closed"}]" -fill #8fa3bf -font {TkFixedFont 8}
}
proc pickMove {d} {
    global g
    set n [expr {$g(sel) + $d}]
    if {$n < 0 || $n >= [count]} return
    set g(sel) $n; sfx move; drawPicker
}
proc pickPlay {n} {
    if {![isOpen $n]} { sfx crash; return }
    sfx start; start $n
}
proc pickTap {x y} {
    global g
    if {$y > 188} {
        if {$x < 54} { pickMove -10 } elseif {$x > 366} { pickMove [expr {min(10, [count] - 1 - $g(sel))}] }
        return
    }
    set col [expr {int(($x - 4) / 83)}]; set row [expr {int(($y - 4) / 92)}]
    if {$col < 0 || $col > 4 || $row < 0 || $row > 1} return
    set n [expr {$g(page) * 10 + $row * 5 + $col}]
    if {$n >= [count]} return
    if {$n == $g(sel) || $::toy(touch)} { set g(sel) $n; pickPlay $n } else { set g(sel) $n; sfx move; drawPicker }
}
proc miniStars {c x y n} {
    for {set k 0} {$k < 3} {incr k} {
        set cx [expr {$x - 5 - (2 - $k) * 11}]; set pts {}
        for {set i 0} {$i < 10} {incr i} {
            set r [expr {$i % 2 ? 2.2 : 5}]; set a [expr {-1.5708 + $i * 0.6283}]
            lappend pts [expr {$cx + $r * cos($a)}] [expr {$y + $r * sin($a)}]
        }
        $c create polygon {*}$pts -fill [expr {$k < $n ? "#ffc93c" : "#4a5a78"}] -width 0
    }
}

title
tick
