# title: Lamplighter
# widget: ttk::notebook
# page: docs/widgets/panes.md
# pitch: Light the lamps of a hill town before the night comes. Each tab of the notebook is one street of the level.
# order: 1

# Lamplighter. Night falls on a hill town, and you carry the last flame.
# Each level is a walk through 2 or 3 streets, and each street is a tab
# of the ttk::notebook. Walk off the right edge to open the next tab.
# Touch a lamp to light it: each lamp pushes the night back. Light all
# the lamps of a level to open its gate. A click on a tab that you saw
# takes you back to its start.
#
# Touch. The game reads a tap on its canvas itself (toy(direct) tells the
# host that it needs no touch buttons). When the host sets toy(touch) to
# 1, a level starts in the auto mode: the hero walks by itself, turns
# back at the closed gate and at the left edge, and waits at a wall. A
# tap anywhere on the street jumps, always the full height. The title
# has an extra entry after the levels, the endless run: one street with
# no end, built ahead of the view by a seeded generator (see "The endless
# run" below). A tap on the left third of a title, a pause, or an end
# screen goes left or back to the title, a tap on the right third goes
# right, and a tap in the middle is A. The mark "II" at the top right
# pauses a level on a touch screen.
#
# The streets. After the five levels made by hand, the list has the
# streets of the generator of the endless run (`streets`): each one a
# seed, a length, a style, modifiers, and a theme, with a gate at its
# end. A bot that taps where the generator proved a tap walks each
# street before it ships, and tests/toys.sh walks it again. The title
# gives Continue, the picker of all levels and streets, and the endless
# run. A street opens when one of the three before it is done.

set W 472; set H 232
array set toy {sfx {} music title save {} calm 0 direct 1 orient landscape}
if {![info exists toy(touch)]} { set toy(touch) 0 }
set toy(help) "Tap to jump. The hero walks by itself."
proc sfx {name} { lappend ::toy(sfx) $name }

# The palette: dusk and night, mixed by the dark of the level.
array set dusk {sky0 #24204a sky1 #4a3366 sky2 #9a4f6e sky3 #e0885e hill #3a2c52 hill2 #2c2242 ground #241b36 edge #6f5a8f}
array set night {sky0 #080a1c sky1 #10142e sky2 #1a1d3e sky3 #262650 hill #141530 hill2 #0f1026 ground #0c0b1a edge #2e2c52}
set ink(text) #f6ecd6; set ink(dim) #a89cc4; set ink(gold) #ffd27a; set ink(flame) #ff9a3c
set ink(lampoff) #4c4466; set ink(cloak) #4a86a8; set ink(face) #f2d2ac; set ink(water) #2b3f74

proc mix {a b t} {
    scan $a #%2x%2x%2x r1 g1 b1
    scan $b #%2x%2x%2x r2 g2 b2
    set t [expr {max(0.0, min(1.0, $t))}]
    format #%02x%02x%02x [expr {int($r1 + ($r2 - $r1) * $t)}] [expr {int($g1 + ($g2 - $g1) * $t)}] [expr {int($b1 + ($b2 - $b1) * $t)}]
}
proc ease {t} { expr {$t < 0.5 ? 4 * $t * $t * $t : 1 - pow(-2 * $t + 2, 3) / 2} }

# The levels. Each street has blocks {x0 top x1} that go to the floor,
# ledges {x0 y x1} that you can jump up through, lamps {x y}, springs
# {x y}, boats {x0 y x1 dx frames} that swing, crumbling boards {x0 y x1},
# and water {x0 x1}. The gate is at the right of the last street.
set levels {
    {"Lantern Lane" {
        {Gatehouse {{0 196 472}} {} {{236 166}} {} {} {} {}}
        {Bakery {{0 196 180} {180 176 300} {300 196 472}} {} {{240 146} {420 166}} {} {} {} {}}
    }}
    {"Mill Steps" {
        {Millrace {{0 196 150} {250 196 472}} {{150 170 250}} {{200 140} {400 166}} {} {} {} {{150 250}}}
        {Mill {{0 196 472}} {{120 160 200} {230 124 310} {340 88 420}} {{380 58}} {{60 196}} {} {} {}}
        {Granary {{0 196 120} {120 150 240} {240 196 472}} {} {{180 120} {360 166}} {} {} {} {}}
    }}
    {"The Ford" {
        {Bank {{0 196 110} {340 196 472}} {} {{60 166} {410 166}} {} {{126 190 226 80 180}} {} {{110 340}}}
        {Shallows {{0 196 80} {400 196 472}} {{196 150 276}} {{236 120}} {} {{90 190 166 70 150} {296 190 366 -60 150}} {} {{80 400}}}
        {"Far Bank" {{0 196 472}} {{160 160 230} {270 128 340}} {{300 98} {440 166}} {} {} {} {}}
    }}
    {"Bell Tower" {
        {Square {{0 196 472}} {{90 166 160} {200 140 270}} {{235 110}} {{360 196}} {} {} {}}
        {Stairwell {{0 196 90} {380 196 472}} {} {{430 166}} {} {} {{100 176 160} {180 150 240} {260 124 320} {330 150 380}} {{90 380}}}
        {Belfry {{0 196 472}} {{60 160 130} {160 124 230} {270 92 340} {370 60 440}} {{405 30} {100 130}} {} {} {} {}}
    }}
    {"Hilltop" {
        {Orchard {{0 196 130} {210 176 300} {380 196 472}} {} {{255 146} {430 166}} {{100 196}} {} {} {{130 210} {300 380}}}
        {Ridge {{0 196 70} {400 196 472}} {} {{250 84}} {} {{80 186 170 90 200} {250 160 340 -100 200}} {{180 120 270}} {{70 400}}}
        {Summit {{0 196 472}} {{110 166 180} {220 136 290} {330 106 400}} {{365 76} {150 136} {40 166}} {{40 196}} {} {} {}}
    }}
}

# The notebook in the colors of the night: the tabs are the street signs.
ztk::style add {
    TNotebook { background-color: #15122a; }
    TNotebook::client { background-color: #15122a; border: 1px solid #3a3358; border-radius: 6px; }
    TNotebook::tab, TNotebook::tab-selected, TNotebook::tab-hover, TNotebook::tab-disabled { color: #8f86b0; padding: 4px 12px; }
    TNotebook::tab-selected, TNotebook::tab-hover { color: #f6ecd6; }
    TNotebook::tab-selected { background-color: #15122a; border-color: #3a3358; }
    TNotebook::tab-disabled { opacity: 0.4; }
    TNotebook::indicator { background-color: #ffd27a; }
}
. configure -background #15122a
ttk::notebook .nb
pack .nb -fill both -expand 1 -padx 4 -pady 4
for {set i 0} {$i < 3} {incr i} {
    canvas .nb.s$i -width $W -height $H -highlightthickness 0 -background $dusk(sky0)
}

# The state of the run.
array set g {state title level 0 scene 0 dark 0 frames 0 shake 0 freeze 0 pick 0 clear 0 msgT 0 unlocked 1 auto 0 cam 0 paused 0 picked 0}
# The best score of the endless run and the seed of the next run.
array set run {best 0 next 1}
array set best {}
array set h {x 30 y 150 vx 0 vy 0 ground 1 coyote 0 buffer 0 face 1 sx 1 sy 1 step 0 spawnS 0 spawnX 30 spawnY 150 ride -1 crumble -1}
array set hold {left 0 right 0 jump 0}
set parts {}

proc toy_restore {data} {
    global g best
    if {[catch {dict get $data unlocked} u]} return
    set g(unlocked) [expr {max(1, min(5, $u))}]
    if {![catch {dict get $data best} b]} { array set best $b }
    if {![catch {dict get $data run} r] && [string is integer -strict $r]} { set ::run(best) $r }
    if {![catch {dict get $data seed} r] && [string is integer -strict $r]} { set ::run(next) $r }
    if {![catch {dict get $data streets} r]} { catch { array set ::sbest $r } }
    title
}
proc save {} { set ::toy(save) [list unlocked $::g(unlocked) best [array get ::best] run $::run(best) seed $::run(next) streets [array get ::sbest]] }

# The entries of the title: the open levels, then the endless run.
proc picks {} { list continue levels run }
proc pickAt {d} {
    global g
    set p [picks]
    set i [expr {[lsearch -exact $p $g(pick)] + $d}]
    if {$i < 0 || $i >= [llength $p]} return
    set g(pick) [lindex $p $i]; sfx move; title
}

proc toy_input {key state} {
    global g hold h run
    set on [expr {$state eq "press"}]
    if {$g(paused)} { if {$on} { unpause }; return }
    switch $g(state) {
        title {
            if {!$on} return
            switch $key {
                left { pickAt -1 }
                right { pickAt 1 }
                a - start - up { sfx start; switch $g(pick) { run { runStart } levels { picker [continueAt] } default { playLevel [continueAt] } } }
            }
        }
        play {
            switch $key {
                left - right { set hold($key) $on; if {$on} { set g(auto) 0 } }
                a - up - b {
                    set hold(jump) $on
                    if {$on} { set h(buffer) 7 } elseif {$h(vy) < -2 && !$g(auto)} { set h(vy) [expr {$h(vy) * 0.45}] }
                }
            }
        }
        run {
            if {$on && $key in {a up b}} { set run(press) 1 }
        }
        pick {
            if {!$on} return
            switch $key { left { pickMove -1 } right { pickMove 1 } up { pickMove -5 } down { pickMove 5 } a - start { pickPlay $g(sel) } b { title } }
        }
        streetclear {
            if {$on && $key in {a start up}} { sfx start; playLevel [expr {[isOpen [expr {$g(level) + 1}]] && $g(level) + 1 < [count] ? $g(level) + 1 : [continueAt]}] } elseif {$on && $key eq "b"} { playLevel $g(level) }
        }
        runover {
            if {$on && $key in {a start up}} { sfx start; if {$run(limit)} { playLevel $g(level) } else { runStart } } elseif {$on && $key eq "b"} { title }
        }
        clear - night - done {
            if {$on && $key in {a start up}} {
                if {$g(state) eq "night"} { sfx start; start $g(level) } \
                elseif {$g(state) eq "done"} { set g(state) title; title } \
                elseif {$g(level) < 4} { sfx start; start [expr {$g(level) + 1}] } \
                else { set g(state) done; ending }
            }
        }
    }
}

# Draws one street on its canvas. The lit lamps keep their glow.
proc street {i} {
    global levels g W H dusk ink
    set c .nb.s$i
    $c delete all
    lassign [lindex $levels $g(level) 1 $i] name blocks ledges lamps springs boats crumbles water
    backdrop $c $i
    foreach wt $water { lassign $wt x0 x1; $c create rectangle $x0 206 $x1 $H -width 0 -fill $ink(water) -tags water
        for {set x [expr {$x0 + 6}]} {$x < $x1 - 6} {incr x 18} { $c create line $x 210 [expr {$x + 8}] 210 -fill #6a86c8 -width 2 -tags ripple } }
    foreach b $blocks { lassign $b x0 y x1
        $c create rectangle $x0 $y $x1 $H -width 0 -tags ground
        $c create rectangle $x0 $y $x1 [expr {$y + 3}] -width 0 -tags edge
        for {set x [expr {$x0 + 7}]} {$x < $x1 - 4} {incr x 23} { $c create line $x $y [expr {$x - 2}] [expr {$y - 4}] $x $y [expr {$x + 3}] [expr {$y - 5}] -fill #7d6aa0 -tags tuft } }
    foreach l $ledges { lassign $l x0 y x1
        $c create rectangle $x0 $y $x1 [expr {$y + 6}] -width 0 -tags ground
        $c create rectangle $x0 $y $x1 [expr {$y + 2}] -width 0 -tags edge }
    set n 0
    foreach cr $crumbles { lassign $cr x0 y x1
        $c create rectangle $x0 $y $x1 [expr {$y + 5}] -width 0 -fill #8a6a4a -tags "crumble cr$n"
        for {set x [expr {$x0 + 10}]} {$x < $x1} {incr x 12} { $c create line $x $y $x [expr {$y + 5}] -fill #5a4430 -tags "crumble cr$n" }
        incr n }
    set n 0
    foreach bt $boats { lassign $bt x0 y x1
        $c create polygon $x0 $y $x1 $y [expr {$x1 - 6}] [expr {$y + 8}] [expr {$x0 + 6}] [expr {$y + 8}] -fill #a0703c -outline #d09a5a -tags "boat bt$n"
        incr n }
    foreach s $springs { lassign $s x y
        $c create rectangle [expr {$x - 9}] [expr {$y - 5}] [expr {$x + 9}] $y -width 0 -fill #5fb27a -tags spring
        $c create rectangle [expr {$x - 9}] [expr {$y - 7}] [expr {$x + 9}] [expr {$y - 5}] -width 0 -fill #a6e6b2 -tags spring }
    set n 0
    foreach l $lamps { lassign $l x y
        foreach r {40 33 27 21 15 10} k {6 5 4 3 2 1} { $c create oval [expr {$x - $r}] [expr {$y - $r}] [expr {$x + $r}] [expr {$y + $r}] -width 0 -state hidden -tags "glow glow$n g$k" }
        $c create rectangle [expr {$x - 1}] [expr {$y + 6}] [expr {$x + 1}] [expr {$y + 30}] -width 0 -fill #1a1426 -tags post
        $c create polygon [expr {$x - 6}] [expr {$y - 4}] [expr {$x + 6}] [expr {$y - 4}] [expr {$x + 4}] [expr {$y + 6}] [expr {$x - 4}] [expr {$y + 6}] -fill $ink(lampoff) -outline #1a1426 -tags "lamp lamp$n"
        $c create polygon [expr {$x - 8}] [expr {$y - 4}] $x [expr {$y - 10}] [expr {$x + 8}] [expr {$y - 4}] -fill #1a1426 -width 0 -tags post
        incr n }
    if {$i == [llength [lindex $levels $g(level) 1]] - 1} {
        # The gate of the level: bars that go up when each lamp is lit.
        $c create rectangle 440 120 444 196 -width 0 -fill #1a1426 -tags gatepost
        $c create rectangle 466 120 470 196 -width 0 -fill #1a1426 -tags gatepost
        for {set x 446} {$x < 466} {incr x 5} { $c create rectangle $x 124 [expr {$x + 2}] 196 -width 0 -fill #8f86b0 -tags bars }
    }
    overlay $c
    paint $i
}

# The sky, the stars, the hills, and the roofs of a street.
proc backdrop {c i} {
    global g W H dusk
    # The sky in four bands, and stars that come out with the night.
    for {set k 0} {$k < 20} {incr k} { $c create rectangle 0 [expr {$k * 9}] $W [expr {$k == 19 ? $H : ($k + 1) * 9}] -width 0 -tags "sky sky$k" }
    for {set k 0} {$k < 26} {incr k} {
        set x [expr {($k * 131 + $i * 57 + $g(level) * 23) % $W}]; set y [expr {($k * 37 + $i * 11) % 40}]
        $c create rectangle $x $y [expr {$x + 2}] [expr {$y + 2}] -width 0 -fill $dusk(sky0) -tags "star"
    }
    # Two lines of hills, then the roofs of the town.
    set pts {}; for {set x 0} {$x <= $W + 40} {incr x 40} { lappend pts $x [expr {150 + 18 * sin(($x + $i * 90 + $g(level) * 40) / 70.0)}] }
    $c create polygon 0 $H {*}$pts $W $H -width 0 -tags hill
    set pts {}; for {set x 0} {$x <= $W + 30} {incr x 30} { lappend pts $x [expr {170 + 10 * sin(($x * 1.7 + $i * 40) / 50.0)}] }
    $c create polygon 0 $H {*}$pts $W $H -width 0 -tags hill2
    for {set x 10} {$x < $W} {incr x 70} {
        set w [expr {30 + ($x * 7 + $i) % 20}]; set top [expr {150 + ($x * 3 + $g(level) * 5) % 20}]
        $c create polygon $x 190 $x $top [expr {$x + $w / 2}] [expr {$top - 14}] [expr {$x + $w}] $top [expr {$x + $w}] 190 -width 0 -tags "hill2 roof"
        $c create rectangle [expr {$x + 8}] [expr {$top + 8}] [expr {$x + 13}] [expr {$top + 14}] -width 0 -fill #e8b86a -tags "window roof"
    }
}
# The hero, the particles, the HUD, and the message of a street.
proc overlay {c} {
    global W ink g toy
    # The hero: a cloak, a face, a hat, and the flame on a pole.
    $c create rectangle 0 0 1 1 -width 0 -fill $ink(cloak) -tags "hero hcloak"
    $c create rectangle 0 0 1 1 -width 0 -fill $ink(face) -tags "hero hface"
    $c create rectangle 0 0 1 1 -width 0 -fill #1a1426 -tags "hero hhat"
    $c create line 0 0 1 1 -fill #c8b088 -width 2 -tags "hero hpole"
    $c create oval 0 0 1 1 -width 0 -fill $ink(flame) -tags "hero hflame"
    $c create oval 0 0 1 1 -width 0 -fill $ink(gold) -tags "hero hcore"
    for {set k 0} {$k < 20} {incr k} { $c create rectangle -9 -9 -8 -8 -width 0 -fill $ink(gold) -tags "part p$k"; set ::pcolor($k) $ink(gold) }
    $c create text 8 6 -anchor nw -fill $ink(text) -font {TkFixedFont 10 bold} -tags hud
    $c create rectangle 360 9 464 15 -outline $ink(dim) -width 1 -tags hudbar
    $c create rectangle 361 10 463 14 -width 0 -fill $ink(gold) -tags hudfill
    $c create text [expr {$W / 2}] 92 -fill $ink(text) -font {TkFixedFont 20 bold} -tags "msg"
    $c create text [expr {$W / 2}] 122 -fill $ink(dim) -font {TkFixedFont 10 bold} -tags "msg2"
    # On a touch screen the bar of the night moves left for the mark of
    # the pause.
    if {$toy(touch) || $g(state) eq "run"} {
        $c move hudbar -28 0; $c move hudfill -28 0
        $c create rectangle 448 6 452 20 -width 0 -fill $ink(dim) -tags pausemark
        $c create rectangle 457 6 461 20 -width 0 -fill $ink(dim) -tags pausemark
    }
}

# The colors of a street for the dark of the level, from 0 to 1.
proc paint {i} {
    global dusk night g
    set c .nb.s$i
    set t [ease $g(dark)]
    # Twenty bands of the sky, mixed between the four colors of the palette.
    for {set k 0} {$k < 20} {incr k} {
        set u [expr {$k / 19.0 * 3}]; set a [expr {min(2, int($u))}]; set f [expr {$u - $a}]
        set top [mix $dusk(sky$a) $dusk(sky[expr {$a + 1}]) $f]
        set low [mix $night(sky$a) $night(sky[expr {$a + 1}]) $f]
        $c itemconfigure sky$k -fill [mix $top $low $t]
    }
    foreach k {hill hill2 ground edge} { $c itemconfigure $k -fill [mix $dusk($k) $night($k) $t] }
    $c itemconfigure star -fill [mix [mix $dusk(sky0) $night(sky0) $t] #dcd6ff [expr {($t - 0.3) * 1.6}]]
    $c configure -background [mix $dusk(sky0) $night(sky0) $t]
    # Each glow mixes the gold of the lamp into the sky behind it.
    set sky [mix $dusk(sky1) $night(sky1) $t]
    foreach k {6 5 4 3 2 1} f {0.07 0.13 0.2 0.29 0.4 0.56} { $c itemconfigure g$k -fill [mix $sky #ffd27a $f] }
}

proc lvl {} { lindex $::levels $::g(level) 1 }
# The parts of the current street, read once when you enter it.
proc loadStreet {} {
    foreach what {name blocks ledges lamps springs boats crumbles water} v [lindex [lvl] $::g(scene)] { set ::cur($what) $v }
}
proc data {what} { return $::cur($what) }

proc start {n} {
    global g h levels toy lit crumb
    array set g [list state play level $n scene 0 dark 0 frames 0 shake 0 freeze 0 clear 0 msgT 120 auto $toy(touch) cam 0 paused 0]
    array unset lit; array unset crumb
    set toy(music) play
    set scenes [lvl]
    foreach t [.nb tabs] { .nb forget $t }
    for {set i 0} {$i < [llength $scenes]} {incr i} {
        .nb add .nb.s$i -text [lindex $scenes $i 0] -state [expr {$i ? "disabled" : "normal"}]
        street $i
    }
    tabtext
    array set h {x 24 y 150 vx 0 vy 0 ground 0 coyote 0 buffer 0 face 1 sx 1 sy 1 ride -1 crumble -1}
    array set h {spawnS 0 spawnX 24 spawnY 150}
    .nb select 0
    enter 0 24
    say [lindex $levels $n 0] "Level [expr {$n + 1}] of 5"
}

# The name of each tab, with a dot for each lamp: lit or not.
proc tabtext {} {
    global lit
    set i 0
    foreach s [lvl] {
        set dots ""
        for {set k 0} {$k < [llength [lindex $s 3]]} {incr k} { append dots [expr {[info exists lit($i,$k)] ? "●" : "○"}] }
        .nb tab $i -text "[lindex $s 0] $dots"
        incr i
    }
}

proc say {a b} {
    set c .nb.s$::g(scene)
    $c itemconfigure msg -text $a
    $c itemconfigure msg2 -text $b
    set ::g(msgT) 150
}

# A click on a tab of a street that you saw takes you to its start.
bind .nb <<NotebookTabChanged>> {
    set n [.nb index current]
    if {$g(state) eq "play" && $n != $g(scene)} { enter $n 24; set h(y) 120; set h(vy) 0 }
}
proc enter {n x} {
    global g h
    foreach i {0 1 2} { if {[winfo exists .nb.s$i]} { .nb.s$i itemconfigure hero -state hidden } }
    set g(scene) $n; set h(x) $x
    loadStreet
    .nb.s$n itemconfigure hero -state normal
    paint $n
    if {[.nb index current] != $n} { .nb select $n }
}

proc burst {x y n color {up 0}} {
    global parts
    for {set k 0} {$k < $n} {incr k} {
        set a [expr {rand() * 6.283}]; set s [expr {0.6 + rand() * 1.8}]
        lappend parts [list $x $y [expr {cos($a) * $s}] [expr {sin($a) * $s - $up}] [expr {24 + int(rand() * 18)}] $color]
    }
    set parts [lrange $parts end-19 end]
}

proc hurt {} {
    global h g
    sfx hurt
    set g(shake) 10
    set g(dark) [expr {min(1.0, $g(dark) + 0.05)}]
    burst $h(x) $h(y) 12 #ff9a3c 1
    if {$h(spawnS) != $g(scene)} { enter $h(spawnS) $h(spawnX) }
    set h(x) $h(spawnX); set h(y) $h(spawnY); set h(vx) 0; set h(vy) 0; set h(face) 1
}

# The solid tops under the feet: blocks, ledges, boats, and boards.
proc floors {} {
    global g h crumb
    set out {}
    foreach b [data blocks] { lappend out [concat $b solid -1] }
    foreach l [data ledges] { lappend out [concat $l ledge -1] }
    set n 0
    foreach bt [data boats] {
        lassign $bt x0 y x1 dx per
        set off [expr {$dx * sin($g(frames) * 6.283 / $per)}]
        lappend out [list [expr {$x0 + $off}] $y [expr {$x1 + $off}] boat $n]
        incr n
    }
    set n 0
    foreach cr [data crumbles] {
        if {![info exists crumb($g(scene),$n)] || [lindex $crumb($g(scene),$n) 0] < 40} { lappend out [concat $cr crumble $n] }
        incr n
    }
    return $out
}

# The auto mode waits on a boat, and where the next step is over the
# water with no floor under it.
proc waits {} {
    global h
    if {$h(ride) >= 0} { return 1 }
    set ax [expr {$h(x) + $h(face) * 9}]
    foreach wt [data water] { lassign $wt x0 x1; if {$ax > $x0 && $ax < $x1} { set wet 1 } }
    if {![info exists wet]} { return 0 }
    foreach f [floors] { lassign $f x0 y x1; if {abs($h(y) + 7 - $y) < 0.01 && $ax > $x0 && $ax < $x1} { return 0 } }
    return 1
}

proc tick {} {
    global g
    after 16 tick
    if {$g(paused)} return
    if {$g(state) eq "title"} { titleTick; return }
    if {$g(freeze) > 0} { incr g(freeze) -1; return }
    if {$g(state) eq "play"} { step }
    if {$g(state) eq "run"} { runStep }
    draw
}

proc step {} {
    global g h hold lit crumb toy levels
    incr g(frames)
    # The auto mode: the hero walks the way it faces, and a jump is
    # always full.
    if {$g(auto)} { set hold(left) [expr {$h(face) < 0}]; set hold(right) [expr {$h(face) > 0}]; if {$h(ground) && $h(buffer) == 0} { set hold(jump) 0 } }
    # On a boat, and at the edge of the water, the hero of the auto mode
    # stops and waits for a tap.
    if {$g(auto) && $h(ground) && $h(buffer) == 0 && [waits]} { set hold(left) 0; set hold(right) 0 }
    set c .nb.s$g(scene)
    # The night comes in about 100 seconds; each lamp holds it back.
    set g(dark) [expr {min(1.0, $g(dark) + 1.0 / 6000)}]
    if {$g(frames) % 20 == 0} { paint $g(scene) }
    if {$g(dark) >= 1.0} {
        set g(state) night; set toy(music) ""; sfx lose
        say "Night fell" [expr {$toy(touch) ? "Tap to try again" : "Press A to try again"}]; return
    }
    # Run: speed up on a press, slow down on a release, less in the air.
    set dir [expr {$hold(right) - $hold(left)}]
    set acc [expr {$h(ground) ? 0.45 : 0.28}]
    if {$dir != 0} {
        set h(face) $dir
        set h(vx) [expr {max(-2.7, min(2.7, $h(vx) + $dir * $acc))}]
    } else {
        set f [expr {$h(ground) ? 0.42 : 0.12}]
        set h(vx) [expr {abs($h(vx)) <= $f ? 0 : $h(vx) - ($h(vx) > 0 ? $f : -$f)}]
    }
    # A jump: the press waits 7 frames (the buffer), and the ground
    # stays for 6 frames after the edge (coyote time).
    if {$h(buffer) > 0} { incr h(buffer) -1 }
    if {$h(ground)} { set h(coyote) 6 } elseif {$h(coyote) > 0} { incr h(coyote) -1 }
    if {$h(buffer) > 0 && $h(coyote) > 0} {
        if {$g(auto)} { set h(vx) [expr {$h(face) * 2.7}] }
        set h(vy) -6.3; set h(buffer) 0; set h(coyote) 0; set h(ground) 0; set h(ride) -1
        set h(sx) 0.7; set h(sy) 1.35; sfx jump
        burst $h(x) [expr {$h(y) + 7}] 4 #c8b8e0
    }
    set h(vy) [expr {min(6.0, $h(vy) + ($h(vy) < 0 && ($hold(jump) || $g(auto)) ? 0.30 : 0.42))}]
    # Ride a boat: move with it.
    if {$h(ride) >= 0} {
        foreach f [floors] { lassign $f x0 y x1 kind n; if {$kind eq "boat" && $n == $h(ride)} { set h(x) [expr {$h(x) + ($x0 - $h(rideX))}]; set h(rideX) $x0 } }
    }
    set h(x) [expr {$h(x) + $h(vx)}]
    # The sides of the blocks.
    foreach b [data blocks] {
        lassign $b x0 top x1
        if {$h(y) + 7 > $top + 2 && $h(x) + 5 > $x0 && $h(x) - 5 < $x1} {
            set h(x) [expr {$h(vx) > 0 ? $x0 - 5 : $x1 + 5}]; set h(vx) 0
        }
    }
    set oy $h(y)
    set h(y) [expr {$h(y) + $h(vy)}]
    set was $h(ground)
    set h(ground) 0
    if {$h(vy) >= 0} {
        foreach f [floors] {
            lassign $f x0 y x1 kind n
            if {$oy + 7 <= $y + 1 && $h(y) + 7 >= $y && $h(x) + 4 > $x0 && $h(x) - 4 < $x1} {
                set h(y) [expr {$y - 7}]
                if {!$was && $h(vy) > 2.5} {
                    set h(sx) 1.35; set h(sy) 0.7; sfx land
                    burst $h(x) $y [expr {$h(vy) > 5 ? 8 : 4}] #c8b8e0
                    if {$h(vy) > 5.5} { set g(shake) 4 }
                }
                set h(vy) 0; set h(ground) 1
                set h(ride) [expr {$kind eq "boat" ? $n : -1}]
                if {$kind eq "boat"} { set h(rideX) $x0 }
                if {$kind eq "crumble" && ![info exists crumb($g(scene),$n)]} { set crumb($g(scene),$n) {0} }
                break
            }
        }
    }
    if {!$h(ground)} { set h(ride) -1 }
    # The boards break 40 frames after a step, and come back after 3 s.
    foreach k [array names crumb $g(scene),*] {
        set n [lindex [split $k ,] 1]
        set t [expr {[lindex $crumb($k) 0] + 1}]
        set crumb($k) $t
        if {$t == 40} { sfx crash; .nb.s$g(scene) itemconfigure cr$n -state hidden; lassign [lindex [data crumbles] $n] x0 y x1; burst [expr {($x0 + $x1) / 2}] $y 10 #8a6a4a }
        if {$t > 220} { unset crumb($k); .nb.s$g(scene) itemconfigure cr$n -state normal }
        if {$t < 40 && $t % 6 < 3} { .nb.s$g(scene) move cr$n [expr {$t % 2 ? 1 : -1}] 0 }
    }
    # A spring sends you high.
    foreach s [data springs] {
        lassign $s sx sy
        if {$h(ground) && abs($h(x) - $sx) < 10 && abs($h(y) + 7 - $sy) < 3} {
            set h(vy) -9.6; set h(ground) 0; set h(sx) 0.6; set h(sy) 1.5; sfx pop; burst $sx $sy 6 #a6e6b2 1
        }
    }
    # The lamps.
    set k 0
    foreach l [data lamps] {
        lassign $l lx ly
        if {![info exists lit($g(scene),$k)] && abs($h(x) - $lx) < 11 && abs($h(y) - 4 - $ly) < 22} {
            set lit($g(scene),$k) 1
            $c itemconfigure lamp$k -fill #ffd27a
            $c itemconfigure glow$k -state normal
            $c raise glow$k window
            $c lower glow$k post
            set g(dark) [expr {max(0.0, $g(dark) - 0.22)}]
            paint $g(scene)
            burst $lx $ly 16 #ffd27a 0.5
            set g(freeze) 4; set g(shake) 3; sfx light
            tabtext
            if {[allLit]} { sfx win; say "The gate is open" "Walk on to the right" }
        }
        incr k
    }
    # The edges of a street.
    set last [expr {[llength [lvl]] - 1}]
    if {$h(x) > $::W - 4} {
        if {$g(scene) < $last} {
            set n [expr {$g(scene) + 1}]
            .nb tab $n -state normal
            set h(spawnS) $n; set h(spawnX) 20; set h(spawnY) 150
            enter $n 8; sfx select
        } elseif {[allLit]} { finish; return } else {
            set h(x) [expr {$::W - 4}]
        }
    }
    # In the auto mode the closed gate and the left edge turn the hero, so
    # it walks back to a lamp that it missed.
    if {$g(scene) == $last && ![allLit] && $h(x) > 436} { set h(x) 436; set h(vx) 0; if {$g(auto)} { set h(face) -1 } }
    if {$h(x) < 5} {
        if {$g(scene) > 0} { enter [expr {$g(scene) - 1}] [expr {$::W - 10}] } else { set h(x) 5; if {$g(auto)} { set h(face) 1 } }
    }
    if {$h(y) > $::H + 10} { hurt }
    # Steps on the ground.
    if {$h(ground) && abs($h(vx)) > 1 && [incr h(step)] % 14 == 0} { sfx step }
}

proc allLit {} {
    global lit g
    set i 0
    foreach s [lvl] { for {set k 0} {$k < [llength [lindex $s 3]]} {incr k} { if {![info exists lit($i,$k)]} { return 0 } }; incr i }
    return 1
}

proc finish {} {
    global g best toy
    set secs [expr {$g(frames) / 60.0}]
    set n $g(level)
    set new [expr {![info exists best($n)] || $secs < $best($n)}]
    if {$new} { set best($n) [format %.1f $secs] }
    set g(unlocked) [expr {max($g(unlocked), min(5, $n + 2))}]
    save
    set g(state) clear; set toy(music) ""; sfx win
    set g(shake) 0
    say "[lindex $::levels $n 0] is lit" "[format %.1f $secs] s[expr {$new ? "  new best" : "  best $best($n) s"}]   [expr {$toy(touch) ? "Tap: next" : "A: next"}]"
}

proc ending {} {
    set c .nb.s$::g(scene)
    say "The town is lit" "Thank you for the light. [expr {$::toy(touch) ? "Tap" : "A"}]: title"
    set ::toy(music) title
}

# Moves the items of the street to the state of the frame.
proc draw {} {
    global g h parts ink
    set c .nb.s$g(scene)
    # The squash and the stretch go back to 1.
    set h(sx) [expr {$h(sx) + (1 - $h(sx)) * 0.25}]
    set h(sy) [expr {$h(sy) + (1 - $h(sy)) * 0.25}]
    set ox 0; set oy 0
    if {$g(shake) > 0 && !$::toy(calm)} {
        set ox [expr {int((rand() - 0.5) * $g(shake))}]; set oy [expr {int((rand() - 0.5) * $g(shake))}]
    }
    if {$g(shake) > 0} { incr g(shake) -1 }
    # The camera: 0 in a level, the left edge of the view in the endless run.
    set cam $g(cam)
    set x [expr {$h(x) - $cam + $ox}]; set y [expr {$h(y) + 7 + $oy}]
    set w [expr {6.5 * $h(sx)}]; set hh [expr {19 * $h(sy)}]
    set bob [expr {$h(ground) && abs($h(vx)) > 0.5 ? sin($g(frames) * 0.5) : 0}]
    $c coords hcloak [expr {$x - $w}] [expr {$y - $hh * 0.72}] [expr {$x + $w}] $y
    $c coords hface [expr {$x - $w * 0.7}] [expr {$y - $hh}] [expr {$x + $w * 0.7}] [expr {$y - $hh * 0.68 + $bob}]
    $c coords hhat [expr {$x - $w - 1}] [expr {$y - $hh - 2}] [expr {$x + $w + 1}] [expr {$y - $hh}]
    set px [expr {$x + $h(face) * 7}]; set py [expr {$y - $hh - 6}]
    $c coords hpole [expr {$x + $h(face) * 3}] [expr {$y - 4}] $px $py
    set fl [expr {2.4 + sin($g(frames) * 0.4) * 0.8}]
    $c coords hflame [expr {$px - $fl - 1}] [expr {$py - $fl - 3}] [expr {$px + $fl + 1}] [expr {$py + $fl}]
    $c coords hcore [expr {$px - 1.2}] [expr {$py - 2}] [expr {$px + 1.2}] [expr {$py + 1}]
    if {$g(frames) % 5 == 0 && $g(state) in {play run}} { lappend parts [list [expr {$px + $cam}] [expr {$py - 2}] [expr {(rand() - 0.5) * 0.4}] -0.6 30 #ffb35c] }
    # The particles: embers, dust, and sparks.
    set keep {}
    set k 0
    foreach p $parts {
        lassign $p px py vx vy life color
        if {[incr life -1] <= 0 || $k >= 20} continue
        set px [expr {$px + $vx}]; set py [expr {$py + $vy}]; set vy [expr {$vy + 0.05}]
        set s [expr {$life > 12 ? 2 : 1}]
        $c coords p$k [expr {$px - $cam}] $py [expr {$px - $cam + $s}] [expr {$py + $s}]
        if {$::pcolor($k) ne $color} { $c itemconfigure p$k -fill $color; set ::pcolor($k) $color }
        lappend keep [list $px $py $vx $vy $life $color]
        incr k
    }
    for {} {$k < 20} {incr k} { $c coords p$k -9 -9 -8 -8 }
    set parts $keep
    # The boats swing.
    set n 0
    foreach bt [data boats] {
        lassign $bt x0 y x1 dx per
        set off [expr {$dx * sin($g(frames) * 6.283 / $per)}]
        $c coords bt$n [expr {$x0 + $off}] $y [expr {$x1 + $off}] $y [expr {$x1 + $off - 6}] [expr {$y + 8}] [expr {$x0 + $off + 6}] [expr {$y + 8}]
        incr n
    }
    if {$g(state) ni {run runover} && [allLit]} { foreach id [$c find withtag bars] { lassign [$c coords $id] a b cc d; if {$b > 60} { $c coords $id $a [expr {$b - 2}] $cc [expr {$d - 2}] } } }
    if {$g(state) in {run runover streetclear}} { weatherTick $c }
    if {$g(state) eq "title"} return
    if {$g(state) in {run runover streetclear}} {
        $c itemconfigure hud -text "Lamps $::run(lit)   [expr {int($h(x) / 10)}] m"
    } else {
        $c itemconfigure hud -text "[lindex $::levels $g(level) 0]   [format %02d:%02d [expr {$g(frames) / 3600}] [expr {($g(frames) / 60) % 60}]]"
    }
    set left [expr {1 - $g(dark)}]
    set bx [expr {[lindex [$c coords hudbar] 0] + 1}]
    $c coords hudfill $bx 10 [expr {$bx + 102 * $left}] 14
    $c itemconfigure hudfill -fill [expr {$left < 0.25 && $g(frames) % 30 < 15 && !$::toy(calm) ? "#ff6a5c" : "#ffd27a"}]
    if {$g(msgT) > 0 && $g(state) in {play run} && [incr g(msgT) -1] == 0} { say "" "" }
}

# Three small stars on the canvas c, the last one ending at x: gold for
# each one of n.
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
# The title screen: the first street of the first level, the name, and
# three entries: Continue, all levels and streets, and the endless run.
proc title {} {
    global g levels toy ink best run
    set g(state) title
    set toy(music) title
    foreach t [.nb tabs] { .nb forget $t }
    if {$g(pick) ni [picks]} { set g(pick) continue }
    set g(level) 0; set g(scene) 0; set g(dark) 0.15; set g(cam) 0
    useTheme 0
    unpause
    loadStreet
    .nb add .nb.s0 -text "Lamplighter"
    street 0
    set c .nb.s0
    $c itemconfigure hero -state normal
    $c itemconfigure hud -text ""
    $c itemconfigure hudbar -state hidden; $c itemconfigure hudfill -state hidden; $c itemconfigure pausemark -state hidden
    $c create text 236 64 -text "LAMPLIGHTER" -fill $ink(gold) -font {TkFixedFont 30 bold} -tags title
    switch $g(pick) {
        continue {
            set n [continueAt]
            set name "Continue: [expr {$n + 1}]. [levelName $n]"
            set b "[doneCount] of [count] streets lit"
        }
        levels { set name "All streets"; set b "[openCount] of [count] open" }
        run { set name "Endless street"; set b [expr {$run(best) ? "best $run(best)" : "no run yet"}] }
    }
    $c create text 236 100 -text "◀  $name  ▶" -fill $ink(text) -font {TkFixedFont 12 bold} -tags title
    $c create text 236 122 -text $b -fill $ink(dim) -font {TkFixedFont 10} -tags title
    set help [expr {$toy(touch) ? "Tap here: start      Tap a side: more" : "A or Enter: start      Left and Right: more"}]
    $c create text 236 222 -text $help -fill $ink(dim) -font {TkFixedFont 9 bold} -tags "title blink"
    array set ::h {x 60 y 189 vx 0.8 vy 0 face 1 sx 1 sy 1 ground 1}
    # The lamp of the title is lit.
    $c itemconfigure lamp0 -fill $ink(gold)
    $c itemconfigure glow0 -state normal
    $c raise glow0 window
    $c lower glow0 post
}

# The picker: ten cards on a page, each with a picture of its theme, its
# number, its stars, and the letters of its modifiers. Under the cards:
# the page before, the selected street, and the next page.
proc picker {{sel ""}} {
    global g
    set g(state) pick
    if {$sel ne ""} { set g(sel) [expr {max(0, min([count] - 1, $sel))}] }
    foreach t [.nb tabs] { .nb forget $t }
    .nb add .nb.s0 -text "Streets"
    useTheme 0
    drawPicker
}
proc drawPicker {} {
    global g
    set c .nb.s0
    set g(page) [expr {$g(sel) / 10}]
    $c delete all
    $c configure -background #15122a
    for {set i 0} {$i < 10} {incr i} {
        set n [expr {$g(page) * 10 + $i}]
        if {$n >= [count]} break
        set x0 [expr {6 + ($i % 5) * 92}]; set y0 [expr {6 + ($i / 5) * 86}]
        set open [isOpen $n]
        $c create rectangle $x0 $y0 [expr {$x0 + 88}] [expr {$y0 + 82}] -fill #221c3c \
            -outline [expr {$n == $g(sel) ? "#ffd27a" : "#3a3358"}] -width [expr {$n == $g(sel) ? 3 : 1}]
        # The picture: three bands of the sky of the theme, roofs, and the
        # ground.
        set t [themeInk [levelTheme $n]]
        set d [dict get $t dusk]; set ni [dict get $t night]
        foreach k {0 1 2} {
            set y [expr {$y0 + 4 + $k * 14}]
            $c create rectangle [expr {$x0 + 4}] $y [expr {$x0 + 84}] [expr {$y + 14}] -width 0 -fill [mix [dict get $d sky$k] [dict get $ni sky$k] 0.35]
        }
        set gy [expr {$y0 + 50}]
        for {set x [expr {$x0 + 6}]} {$x < $x0 + 78} {incr x 18} {
            set h [expr {6 + ($x * 7 + $n * 13) % 9}]
            $c create polygon $x $gy $x [expr {$gy - $h}] [expr {$x + 6}] [expr {$gy - $h - 5}] [expr {$x + 12}] [expr {$gy - $h}] [expr {$x + 12}] $gy -width 0 -fill [dict get $ni hill2]
        }
        $c create rectangle [expr {$x0 + 4}] $gy [expr {$x0 + 84}] [expr {$y0 + 56}] -width 0 -fill [dict get $d ground]
        $c create oval [expr {$x0 + 60}] [expr {$gy - 22}] [expr {$x0 + 66}] [expr {$gy - 16}] -width 0 -fill #ffd27a
        set s [stars $n]
        $c create text [expr {$x0 + 6}] [expr {$y0 + 66}] -anchor w -text [expr {$n + 1}] -fill #f6ecd6 -font {TkFixedFont 10 bold}
        miniStars $c [expr {$x0 + 86}] [expr {$y0 + 66}] $s
        $c create text [expr {$x0 + 6}] [expr {$y0 + 76}] -anchor w -text [join [lmap m [levelMods $n] { string index [dict get $::modName $m] 0 }] " "] -fill #a89cc4 -font {TkFixedFont 8 bold}
        if {!$open} {
            $c create rectangle [expr {$x0 + 4}] [expr {$y0 + 4}] [expr {$x0 + 84}] [expr {$y0 + 18}] -width 0 -fill #221c3c
            $c create text [expr {$x0 + 44}] [expr {$y0 + 11}] -text "closed" -fill #a89cc4 -font {TkFixedFont 8 bold}
        }
    }
    foreach {x0 x1 text} {6 58 "◀" 414 466 "▶"} {
        $c create rectangle $x0 182 $x1 226 -fill #2a2346 -outline #3a3358
        $c create text [expr {($x0 + $x1) / 2}] 204 -text $text -fill #f6ecd6 -font {TkFixedFont 12 bold}
    }
    set n $g(sel)
    set line "[expr {$n + 1}]. [levelName $n]"
    set more [concat [list [levelIdea $n]] [lmap m [levelMods $n] { dict get $::modName $m }]]
    $c create text 236 194 -text $line -fill #f6ecd6 -font {TkFixedFont 10 bold}
    $c create text 236 214 -text "[join $more ", "]   [themeName [levelTheme $n]][expr {[isOpen $n] ? "" : "   closed"}]" -fill #a89cc4 -font {TkFixedFont 8}
}
proc pickMove {d} {
    global g
    set n [expr {$g(sel) + $d}]
    if {$n < 0 || $n >= [count]} { sfx move; return }
    set g(sel) $n; sfx move; drawPicker
}
proc pickPlay {n} {
    if {![isOpen $n]} { sfx hurt; return }
    sfx start; playLevel $n
}
# A tap in the picker: a card plays its street on a touch screen; with a
# mouse, the first click selects it.
proc pickTap {x y} {
    global g
    if {$y > 180} {
        if {$x < 60} { pickMove -10 } elseif {$x > 412} { pickMove [expr {min(10, [count] - 1 - $g(sel))}] }
        return
    }
    set col [expr {int(($x - 6) / 92)}]; set row [expr {int(($y - 6) / 86)}]
    if {$col < 0 || $col > 4 || $row < 0 || $row > 1} return
    set n [expr {$g(page) * 10 + $row * 5 + $col}]
    if {$n >= [count]} return
    if {$n == $g(sel) || $::toy(touch)} { set g(sel) $n; pickPlay $n } else { set g(sel) $n; sfx move; drawPicker }
}

# A tap on a canvas of the game. The pointer press of a mouse comes here
# too: it plays the menus, and it jumps in the auto mode and in the run.
proc tap {x y} {
    global g W run
    set third [expr {$x < $W / 3.0 ? "left" : $x > $W * 2 / 3.0 ? "right" : "middle"}]
    if {$g(paused)} { if {$third eq "left"} { title } else { unpause }; return }
    if {$g(state) in {play run} && $x > $W - 60 && $y < 40 && ($::toy(touch) || $g(state) eq "run")} { pause; return }
    switch $g(state) {
        title {
            set g(picked) 1
            switch $third { left { pickAt -1 } right { pickAt 1 } middle { toy_input a press } }
        }
        pick { pickTap $x $y }
        streetclear { toy_input [expr {$third eq "left" ? "b" : "a"}] press }
        play { if {$g(auto)} { toy_input a press } }
        run { set run(press) 1 }
        clear - night - done - runover {
            if {$third eq "left"} { title } else { toy_input a press }
        }
    }
}
proc pause {} {
    global g W
    set g(paused) 1
    set c .nb.s$g(scene)
    $c create rectangle 0 0 $W $::H -width 0 -fill #0c0b1a -tags pausebox
    $c create text [expr {$W / 2}] 100 -text "Paused" -fill $::ink(text) -font {TkFixedFont 20 bold} -tags pausebox
    $c create text [expr {$W / 2}] 132 -text "Tap: play on      Tap the left side: title" -fill $::ink(dim) -font {TkFixedFont 10 bold} -tags pausebox
}
proc unpause {} {
    global g
    set g(paused) 0
    foreach i {0 1 2} { .nb.s$i delete pausebox }
}
for {set i 0} {$i < 3} {incr i} {
    bind .nb.s$i <ButtonPress-1> {tap %x %y}
    bind .nb.s$i <ButtonRelease-1> {if {$g(state) eq "play" && $g(auto)} {toy_input a release}}
}

proc titleTick {} {
    global g h
    incr g(frames)
    set h(x) [expr {$h(x) + 0.8}]
    if {$h(x) > 500} { set h(x) -20 }
    set h(vx) 0.8; set h(ground) 1
    if {$g(frames) % 40 == 0} { .nb.s0 itemconfigure blink -state [expr {$g(frames) % 80 ? "hidden" : "normal"}] }
    draw
}

# The endless run. One street with no end: a generator adds a piece of
# street ahead of the view, and a piece that scrolls off the left goes,
# with its canvas items. The pieces are the parts of the levels: flat
# ground, a lamp at walking height, a high lamp that a jump reaches, a
# gap of water, a step up, a step down, and a board over the water that
# breaks. The hero walks by itself at the speed of its piece, and a tap
# (or A) jumps, always the full height.
#
# The generator is seeded (run(seed)), so a seed gives the same street on
# each platform. Before it adds a piece, it proves that the piece can be
# passed: `trial` runs the physics of the run (`physics`, the code of the
# game itself) over the piece for each frame of a tap, and the piece
# needs a span of at least MINTAP frames where a tap passes it, or no tap
# at all. A piece that fails gets easier and is tried again. The middle
# of the span goes in run(taps), the taps of the bot of the tests.
#
# The night comes faster with the distance, the speed goes up from 1.7 to
# 2.6 pixels a frame, and the pieces get harder, so a run ends: the night
# falls, or the hero falls into the water. The score is 10 for each lamp
# and 1 for each 10 pixels.
set MINTAP 8
proc rnd {} {
    global run
    set run(rs) [expr {($run(rs) * 1103515245 + 12345) % 2147483648}]
    expr {$run(rs) / 2147483648.0}
}
proc speedAt {x} { expr {min(2.6 + $::run(fast), 1.7 + $::run(fast) + $x / 12000.0)} }
# The mix of the pieces of each style: the share of flat, high lamp,
# gap, step up, step down, and board, as running sums.
set styles {
    mixed {0.16 0.36 0.64 0.76 0.86 1}
    roofs {0.08 0.22 0.36 0.62 0.84 1}
    canal {0.08 0.22 0.62 0.70 0.78 1}
    orchard {0.14 0.56 0.74 0.84 0.92 1}
}

# One frame of the physics of the run on the array hv, over the floors
# segs ({x0 top x1 kind id}: kind solid goes to the bottom, crumble is a
# board). cv is the array of the boards that broke. press is 1 for a tap
# in this frame. Gives the events of the frame.
proc physics {hv segs cv v press} {
    upvar 1 $hv h $cv cr
    set ev {}
    if {$press} { set h(buffer) 7 }
    if {$h(buffer) > 0} { incr h(buffer) -1 }
    if {$h(ground)} { set h(coyote) 6 } elseif {$h(coyote) > 0} { incr h(coyote) -1 }
    if {$h(buffer) > 0 && $h(coyote) > 0} {
        set h(vy) -6.3; set h(buffer) 0; set h(coyote) 0; set h(ground) 0
        lappend ev jump
    }
    set h(vy) [expr {min(6.0, $h(vy) + ($h(vy) < 0 ? 0.30 : 0.42))}]
    set nx [expr {$h(x) + $v}]
    set h(wall) 0
    foreach s $segs {
        lassign $s x0 top x1 kind
        if {$kind eq "solid" && $h(y) + 7 > $top + 2 && $nx + 5 > $x0 && $h(x) + 5 <= $x0 + 1} { set nx [expr {$x0 - 5}]; set h(wall) 1 }
    }
    set h(x) $nx
    set oy $h(y)
    set h(y) [expr {$h(y) + $h(vy)}]
    set was $h(ground)
    set h(ground) 0
    if {$h(vy) >= 0} {
        foreach s $segs {
            lassign $s x0 top x1 kind id
            if {$kind eq "crumble" && [info exists cr($id)] && $cr($id) >= 40} continue
            if {$oy + 7 <= $top + 1 && $h(y) + 7 >= $top && $h(x) + 4 > $x0 && $h(x) - 4 < $x1} {
                set h(y) [expr {$top - 7}]
                if {!$was && $h(vy) > 2.5} { lappend ev land }
                set h(vy) 0; set h(ground) 1
                if {$kind eq "crumble" && ![info exists cr($id)]} { set cr($id) 0 }
                break
            }
        }
    }
    # A board breaks 40 frames after a step and comes back after 3 s.
    foreach id [array names cr] {
        set t [incr cr($id)]
        if {$t == 40} { lappend ev [list break $id] }
        if {$t > 220} { unset cr($id); lappend ev [list mend $id] }
    }
    return $ev
}

# Runs the hero over a piece, from the state st (an array get) and the
# boards cst, with a tap in the first frame when press is 1. Gives 1
# when the hero stands at or past x1 in time, with the lamp {x y}
# passed in reach when a lamp is given.
proc trial {segs x1 v st cst press lamp} {
    array set s $st
    array set cr $cst
    set lit [expr {$lamp eq ""}]
    set stuck 0
    set limit [expr {int(($x1 - $s(x)) / $v) + 60}]
    for {set t 0} {$t < $limit} {incr t} {
        physics s $segs cr $v [expr {$press && $t == 0}]
        if {!$lit} { lassign $lamp lx ly; if {abs($s(x) - $lx) < 11 && abs($s(y) - 4 - $ly) < 22} { set lit 1 } }
        # Feet under the lowest floor, or a stop of 12 frames at a wall:
        # no pass.
        set stuck [expr {$s(wall) ? $stuck + 1 : 0}]
        if {$s(y) + 7 > 200 || $stuck > 12} { return 0 }
        if {$s(x) >= $x1 && $s(ground)} { return $lit }
    }
    return 0
}

# The longest span of tap frames that pass a piece from x0 to the place
# x1 past its hazard, on the top top, for a tap while the hero is between
# from and to: {x count}, with x the place of the hero at the middle frame
# of the span. The walk with no tap gives the state of each frame, and a
# trial goes on from it with a tap: first at each 4th frame, which finds
# each span of 8 frames or more, then at each frame out from a hit to the
# ends of its span.
proc tapSpan {segs x0 x1 top v from to {lamp {}}} {
    array set s [list x $x0 y [expr {$top - 7}] vy 0 ground 1 coyote 0 buffer 0 wall 0]
    array set cr {}
    set states {}
    set limit [expr {int(($to - $x0) / $v) + 30}]
    while {$s(x) < $to && $s(y) < $::H && [incr limit -1] > 0} {
        if {$s(x) >= $from} { lappend states [list [array get s] [array get cr]] }
        physics s $segs cr $v 0
    }
    set n [llength $states]
    set best {0 0}
    set done -1
    for {set i 0} {$i < $n} {incr i 4} {
        if {$i <= $done} continue
        if {![trial $segs $x1 $v {*}[lindex $states $i] 1 $lamp]} continue
        set lo $i; set hi $i
        while {$lo > 0 && [trial $segs $x1 $v {*}[lindex $states [expr {$lo - 1}]] 1 $lamp]} { incr lo -1 }
        while {$hi < $n - 1 && [trial $segs $x1 $v {*}[lindex $states [expr {$hi + 1}]] 1 $lamp]} { incr hi }
        set done $hi
        if {$hi - $lo + 1 > [lindex $best 1]} {
            array set m [lindex $states [expr {($lo + $hi) / 2}] 0]
            set best [list $m(x) [expr {$hi - $lo + 1}]]
        }
    }
    return $best
}

# Makes the next piece at run(genX) and adds it to the street.
proc genPiece {} {
    global run MINTAP H
    set x $run(genX); set top $run(top); set v [speedAt $x]; set n $run(count)
    set d [expr {min(1.0, $run(diff) + $x / 15000.0)}]
    # The kind of piece: the first two teach a walk to a lamp and a gap.
    # A street has its gate after its last piece, and flat ground after
    # the gate.
    set gate 0
    if {$run(limit) && $n >= $run(limit)} {
        set kind [expr {$n == $run(limit) ? "gate" : "flat"}]
    } elseif {$n == 0} { set kind lamp } elseif {$n == 1} { set kind gap } else {
        set r [rnd]
        lassign [dict get $::styles $run(style)] a b c e f
        set kind [expr {$r < $a ? "flat" : $r < $b ? "high" : $r < $c ? "gap" : $r < $e ? "up" : $r < $f ? "down" : "board"}]
        if {$kind eq "down" && $top >= 196} { set kind up }
        if {$kind eq "up" && $top <= 140} { set kind down }
        if {$kind eq "board" && $x < ($run(style) eq "canal" ? 600 : 2000)} { set kind gap }
    }
    set p [expr {$n == 1 ? 0.0 : [rnd] * (0.35 + 0.65 * $d)}]
    for {set try 0} {1} {incr try} {
        set lead [expr {50 + int([rnd] * 40)}]
        set lamp {}; set water {}; set new $top; set need 1
        switch $kind {
            gate {
                set len 260; set need 0
                set segs [list [list $x $top [expr {$x + $len}] solid]]
                set gate [expr {$x + 120}]
            }
            flat - lamp {
                set len [expr {150 + int([rnd] * 80)}]
                # The first piece gives 4 s to read the line of the start.
                if {$n == 0} { set len 320 }
                set segs [list [list $x $top [expr {$x + $len}] solid]]
                if {$kind eq "lamp" || ([rnd] < 0.5 && !($run(limit) && $n > $run(limit)))} { set lamp [list [expr {$x + $len / 2}] [expr {$top - 30}]] }
                set need 0
            }
            high {
                set len 200
                set segs [list [list $x $top [expr {$x + $len}] solid]]
                set lamp [list [expr {$x + 120}] [expr {$top - 64 - int($p * 14)}]]
            }
            gap {
                set w [expr {24 + int($p * 50)}]
                if {$x > 4000 && [rnd] < 0.4} { set new [expr {max(140, min(196, $top + (int([rnd] * 3) - 1) * 16))}] }
                set a [expr {$x + $lead}]; set b [expr {$a + $w}]; set len [expr {$lead + $w + 90}]
                set segs [list [list $x $top $a solid] [list $b $new [expr {$x + $len}] solid]]
                set water [list $a $b]
            }
            up {
                set new [expr {max(132, $top - 18 - int($p * 22))}]
                set a [expr {$x + $lead}]; set len [expr {$lead + 110}]
                set segs [list [list $x $top $a solid] [list $a $new [expr {$x + $len}] solid]]
                if {[rnd] < 0.5} { set lamp [list [expr {$a + 60}] [expr {$new - 30}]] }
            }
            down {
                set new [expr {min(196, $top + 16 + int($p * 24))}]
                set a [expr {$x + $lead}]; set len [expr {$lead + 110}]
                set segs [list [list $x $top $a solid] [list $a $new [expr {$x + $len}] solid]]
                set need 0
            }
            board {
                # The board must be crossed in less than 40 frames.
                set w [expr {min(int(36 * $v) - 10, 50 + int($p * 40))}]
                set a [expr {$x + $lead}]; set b [expr {$a + $w}]; set len [expr {$lead + $w + 90}]
                set id [incr run(crid)]
                set segs [list [list $x $top $a solid] [list $a $top $b crumble $id] [list $b $top [expr {$x + $len}] solid]]
                set water [list $a $b]
                set need 0
            }
        }
        set x1 [expr {$x + $len}]
        set tap {}
        set walk [trial $segs [expr {$x1 - 8}] $v [list x $x y [expr {$top - 7}] vy 0 ground 1 coyote 0 buffer 0 wall 0] {} 0 {}]
        # The place of the hazard: the tap comes before it, and the
        # hero must stand past its end. A jump goes at most 110 pixels.
        set at [expr {$kind eq "high" ? [lindex $lamp 0] : $x + $lead}]
        set past [expr {$kind eq "high" ? $at + 12 : $water ne "" ? [lindex $water 1] + 6 : $at + 6}]
        set ok $walk
        if {!$walk || $kind eq "high"} {
            lassign [tapSpan $segs $x $past $top $v [expr {$at - 110}] [expr {$at + 10}] [expr {$kind eq "high" ? $lamp : ""}]] f0 cnt
            set ok [expr {$cnt >= $MINTAP}]
            if {$ok} { set tap $f0 }
            if {$kind eq "high" && !$walk} { set ok 0 }
        }
        if {$ok} break
        # Too hard at this speed: make it easier, and at the end flat.
        set p [expr {$p * 0.5}]
        if {$try > 4} { set kind flat }
    }
    incr run(count)
    set run(genX) $x1; set run(top) $new
    lappend run(pieces) [list $x $x1 $v $n]
    lappend run(segs) {*}$segs
    if {$tap ne ""} { lappend run(taps) $tap }
    if {$lamp ne ""} { lappend run(lamps) [list {*}$lamp $n]; incr run(lampsAll) }
    if {$gate} { set run(gateX) $gate }
    drawPiece $n $segs $water $lamp $gate
}

# The canvas items of a piece, tagged w (they move with the camera) and
# pc$n (they go with the piece).
proc drawPiece {n segs water lamp {gate 0}} {
    global run H ink
    set c .nb.s0
    set o $run(shift)
    set t [list w pc$n]
    set x0 [expr {[lindex $segs 0 0] - $o}]; set x1 [expr {[lindex $segs end 2] - $o}]
    # The roofs of the town behind the street.
    for {set x $x0} {$x < $x1 - 30} {set x [expr {$x + 70}]} {
        set w [expr {30 + int([rnd] * 20)}]; set top [expr {146 + int([rnd] * 22)}]
        $c create polygon $x 196 $x $top [expr {$x + $w / 2}] [expr {$top - 14}] [expr {$x + $w}] $top [expr {$x + $w}] 196 -width 0 -tags [concat $t hill2]
        $c create rectangle [expr {$x + 8}] [expr {$top + 8}] [expr {$x + 13}] [expr {$top + 14}] -width 0 -fill #e8b86a -tags [concat $t window]
    }
    if {$water ne ""} {
        lassign $water a b
        set a [expr {$a - $o}]; set b [expr {$b - $o}]
        $c create rectangle $a 206 $b $H -width 0 -fill $ink(water) -tags [concat $t water]
        for {set x [expr {$a + 6}]} {$x < $b - 6} {set x [expr {$x + 18}]} { $c create line $x 210 [expr {$x + 8}] 210 -fill #6a86c8 -width 2 -tags [concat $t ripple] }
    }
    if {$lamp ne ""} {
        lassign $lamp lx ly
        set lx [expr {$lx - $o}]
        foreach r {40 33 27 21 15 10} k {6 5 4 3 2 1} { $c create oval [expr {$lx - $r}] [expr {$ly - $r}] [expr {$lx + $r}] [expr {$ly + $r}] -width 0 -state hidden -tags [concat $t glow glow$n g$k] }
    }
    foreach s $segs {
        lassign $s a top b kind id
        set a [expr {$a - $o}]; set b [expr {$b - $o}]
        if {$kind eq "solid"} {
            $c create rectangle $a $top $b $H -width 0 -tags [concat $t ground]
            $c create rectangle $a $top $b [expr {$top + 3}] -width 0 -tags [concat $t edge]
            for {set x [expr {$a + 7}]} {$x < $b - 4} {set x [expr {$x + 23}]} { $c create line $x $top [expr {$x - 2}] [expr {$top - 4}] $x $top [expr {$x + 3}] [expr {$top - 5}] -fill #7d6aa0 -tags [concat $t tuft] }
        } else {
            $c create rectangle $a $top $b [expr {$top + 5}] -width 0 -fill #8a6a4a -tags [concat $t cr$id]
            for {set x [expr {$a + 10}]} {$x < $b} {set x [expr {$x + 12}]} { $c create line $x $top $x [expr {$top + 5}] -fill #5a4430 -tags [concat $t cr$id] }
        }
    }
    if {$lamp ne ""} {
        lassign $lamp lx ly
        set lx [expr {$lx - $o}]
        $c create rectangle [expr {$lx - 1}] [expr {$ly + 6}] [expr {$lx + 1}] [expr {$ly + 30}] -width 0 -fill #1a1426 -tags [concat $t post]
        $c create polygon [expr {$lx - 6}] [expr {$ly - 4}] [expr {$lx + 6}] [expr {$ly - 4}] [expr {$lx + 4}] [expr {$ly + 6}] [expr {$lx - 4}] [expr {$ly + 6}] -fill $ink(lampoff) -outline #1a1426 -tags [concat $t lamp$n]
        $c create polygon [expr {$lx - 8}] [expr {$ly - 4}] $lx [expr {$ly - 10}] [expr {$lx + 8}] [expr {$ly - 4}] -fill #1a1426 -width 0 -tags [concat $t post]
    }
    if {$gate} {
        # The gate at the end of a street: it is open when the street is lit.
        set gx [expr {$gate - $o}]
        set top [lindex $segs 0 1]
        $c create rectangle [expr {$gx - 14}] [expr {$top - 76}] [expr {$gx - 10}] $top -width 0 -fill #1a1426 -tags [concat $t gatepost]
        $c create rectangle [expr {$gx + 12}] [expr {$top - 76}] [expr {$gx + 16}] $top -width 0 -fill #1a1426 -tags [concat $t gatepost]
        $c create rectangle [expr {$gx - 14}] [expr {$top - 80}] [expr {$gx + 16}] [expr {$top - 76}] -width 0 -fill #1a1426 -tags [concat $t gatepost]
        $c create oval [expr {$gx - 3}] [expr {$top - 90}] [expr {$gx + 5}] [expr {$top - 82}] -width 0 -fill $ink(gold) -tags [concat $t gatestar]
    }
    $c lower pc$n hero
    paint 0
}

proc runStart {{street {}}} {
    global g h run toy W
    array set g {state run scene 0 dark 0 frames 0 shake 0 freeze 0 msgT 150 cam 0 paused 0 auto 1}
    # A street: {name seed length style mods theme diff}. The endless run
    # has no length.
    lassign [expr {[llength $street] ? $street : {"Endless street" 0 0 mixed {} 0 0}}] sname sseed slen sstyle smods stheme sdiff
    array set run [list limit $slen style $sstyle mods $smods diff $sdiff gateX 0 lampsAll 0 \
        fast [expr {"fast" in $smods ? 0.3 : 0}] night [expr {"short" in $smods ? 1.6 : 1.0}]]
    useTheme $stheme
    set toy(music) play
    if {[llength $street]} { set run(seed) $sseed } elseif {[info exists toy(seed)] && [string is integer -strict $toy(seed)]} { set run(seed) $toy(seed) } else {
        set run(seed) $run(next)
        set run(next) [expr {$run(next) % 99999 + 1}]
        save
    }
    array set run [list rs $run(seed) genX 0 top 196 count 0 segs {} lamps {} pieces {} taps {} shift 0 lit 0 press 0 crid 0]
    array unset ::crumbR
    foreach k {name blocks ledges lamps springs boats crumbles water} { set ::cur($k) {} }
    foreach t [.nb tabs] { .nb forget $t }
    .nb add .nb.s0 -text $sname
    set c .nb.s0
    $c delete all
    backdrop $c 0
    # The roofs of the run come with each piece.
    $c delete roof
    overlay $c
    $c itemconfigure hero -state normal
    paint 0
    array set h {x 30 y 189 vx 2 vy 0 ground 1 coyote 0 buffer 0 face 1 sx 1 sy 1 ride -1 wall 0}
    while {$run(genX) < $W + 200} genPiece
    if {[llength $street]} {
        say $sname [join [concat [list [dict get {mixed "The town" roofs "Roofs" canal "The canal" orchard "The orchard"} $sstyle]] [lmap m $smods { dict get $::modName $m }]] ", "]
    } else {
        say "Endless street" "Tap to jump. Light the lamps. Seed $run(seed)"
    }
}

proc runStep {} {
    global g h run toy W H
    incr g(frames)
    set c .nb.s0
    set v [speedAt 0]
    foreach p $run(pieces) { lassign $p a b pv; if {$h(x) >= $a && $h(x) < $b} { set v $pv; break } }
    set press $run(press); set run(press) 0
    set ev [physics h $run(segs) ::crumbR $v $press]
    set h(vx) $v
    foreach e $ev {
        switch [lindex $e 0] {
            jump { set h(sx) 0.7; set h(sy) 1.35; sfx jump; burst $h(x) [expr {$h(y) + 7}] 4 #c8b8e0 }
            land { set h(sx) 1.35; set h(sy) 0.7; sfx land; burst $h(x) [expr {$h(y) + 7}] 4 #c8b8e0 }
            break { sfx crash; $c itemconfigure cr[lindex $e 1] -state hidden }
            mend { $c itemconfigure cr[lindex $e 1] -state normal }
        }
    }
    # The lamps in reach light.
    set keep {}
    foreach l $run(lamps) {
        lassign $l lx ly n
        if {abs($h(x) - $lx) < 11 && abs($h(y) - 4 - $ly) < 22} {
            incr run(lit)
            $c itemconfigure lamp$n -fill #ffd27a
            $c itemconfigure glow$n -state normal
            set g(dark) [expr {max(0.0, $g(dark) - 0.18)}]
            burst $lx $ly 16 #ffd27a 0.5
            set g(freeze) 3; set g(shake) 3; sfx light
            paint 0
        } else { lappend keep $l }
    }
    set run(lamps) $keep
    # The night comes faster with the distance.
    set g(dark) [expr {min(1.0, $g(dark) + $run(night) * (1 + $h(x) / 8000.0) / 2400.0)}]
    # With the modifier every lamp, a lamp behind the hero ends the try.
    if {"every" in $run(mods) && [llength $run(lamps)] && [lindex $run(lamps) 0 0] < $h(x) - 14} { runOver lamp; return }
    if {$run(gateX) && $h(x) >= $run(gateX)} { streetDone; return }
    if {$g(frames) % 20 == 0} { paint 0 }
    if {$g(dark) >= 1.0} { runOver night; return }
    if {$h(y) > $H + 10} { runOver water; return }
    if {$h(ground) && [incr h(step)] % 14 == 0} { sfx step }
    # The camera keeps the hero at 140 pixels from the left.
    set g(cam) [expr {$h(x) - 140}]
    $c move w [expr {$run(shift) - $g(cam)}] 0
    set run(shift) $g(cam)
    # New pieces ahead, and the pieces behind the view go.
    while {$run(genX) < $g(cam) + $W + 200} genPiece
    while {[llength $run(pieces)] && [lindex $run(pieces) 0 1] < $g(cam) - 40} {
        set n [lindex $run(pieces) 0 3]
        $c delete pc$n
        set run(pieces) [lrange $run(pieces) 1 end]
    }
    set first [lindex $run(pieces) 0 0]
    set run(segs) [lmap s $run(segs) { if {[lindex $s 2] < $first} continue; set s }]
    set run(lamps) [lmap l $run(lamps) { if {[lindex $l 0] < $first} continue; set l }]
    set run(taps) [lmap t $run(taps) { if {$t < $h(x) - 20} continue; set t }]
}

proc runScore {} { expr {$::run(lit) * 10 + int($::h(x) / 10)} }
proc runOver {why} {
    global g run toy
    set g(state) runover; set toy(music) ""; sfx lose
    set score [runScore]
    set new [expr {$score > $run(best)}]
    if {$new} { set run(best) $score }
    save
    set g(shake) [expr {$why eq "water" ? 8 : 0}]
    if {$run(limit)} {
        say [dict get {night "Night fell" water "The flame went out" lamp "A lamp stayed dark"} $why] "[expr {$toy(touch) ? "Tap" : "A"}]: try again"
        set g(msgT) 0
        .nb.s0 itemconfigure pausemark -state hidden
        return
    }
    say [expr {$why eq "night" ? "Night fell" : "The flame went out"}] \
        "Score $score[expr {$new ? "  new best" : "  best $run(best)"}]   seed $run(seed)   [expr {$toy(touch) ? "Tap: again" : "A: again"}]"
    set g(msgT) 0
    .nb.s0 itemconfigure pausemark -state hidden
}

# A host can set toy(touch) after the game starts: the title shows the
# entry of a touch screen then.
trace add variable toy(touch) write {apply {{args} { if {$::g(state) eq "title" && !$::g(picked)} title }}}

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
# The list of streets. `streets` has the streets of the generator that
# ship with the game, from easy to hard: {name seed length style mods
# theme diff}. Length is the count of pieces before the gate, diff the
# difficulty at the start (0 to 1). tools/toys-curate.tcl made the list:
# its bot walked each street with the taps of the generator, and kept
# the streets where the night stays under 80 percent at the gate.
# ---------------------------------------------------------------------
set modName {every "Every lamp" short "Short night" fast "Fast walk"}
set streets {
    {{Harbor Lanes 1} 1537 10 mixed {} 250010 0.0}
    {{Harbor Lanes 2} 2514 10 mixed {} 250010 0.0}
    {{Ember Roofs 1} 1431 14 roofs {} 20008 0.05}
    {{Ember Roofs 2} 2408 14 roofs {} 20008 0.05}
    {{Lagoon Canal 1} 1663 16 canal {} 190008 0.05}
    {{Lagoon Canal 2} 2640 16 canal {} 190008 0.05}
    {{Lagoon Canal 3} 3617 16 canal {} 190008 0.05}
    {{Moss Orchard 1} 1635 18 orchard {} 100004 0.1}
    {{Moss Orchard 2} 2612 18 orchard {} 100004 0.1}
    {{Moss Orchard 3} 3589 18 orchard {} 100004 0.1}
    {{Violet Lanes 1} 1815 18 mixed every 280012 0.1}
    {{Violet Lanes 2} 2792 18 mixed every 280012 0.1}
    {{Violet Lanes 3} 3769 18 mixed every 280012 0.1}
    {{Ember Roofs 3} 2614 20 roofs short 40001 0.15}
    {{Ember Roofs 4} 3591 20 roofs short 40001 0.15}
    {{Ember Roofs 5} 4568 20 roofs short 40001 0.15}
    {{Harbor Canal 1} 1869 22 canal every 210001 0.2}
    {{Harbor Canal 2} 2846 22 canal every 210001 0.2}
    {{Harbor Canal 3} 3823 22 canal every 210001 0.2}
    {{Mint Orchard 1} 1841 24 orchard fast 120009 0.2}
    {{Mint Orchard 2} 2818 24 orchard fast 120009 0.2}
    {{Mint Orchard 3} 3795 24 orchard fast 120009 0.2}
    {{Orchid Lanes 1} 2083 26 mixed {every short} 300005 0.25}
    {{Orchid Lanes 2} 5014 26 mixed {every short} 300005 0.25}
    {{Orchid Lanes 3} 8922 26 mixed {every short} 300005 0.25}
    {{Ember Roofs 6} 1845 28 roofs fast 4 0.3}
    {{Ember Roofs 7} 2822 28 roofs fast 4 0.3}
    {{Ember Roofs 8} 3799 28 roofs fast 4 0.3}
    {{Jade Canal 1} 5008 30 canal {short fast} 170003 0.35}
    {{Jade Canal 2} 19663 30 canal {short fast} 170003 0.35}
    {{Jade Canal 3} 38226 30 canal {short fast} 170003 0.35}
    {{Pollen Orchard 1} 2049 32 orchard {every fast} 80011 0.4}
    {{Pollen Orchard 2} 3026 32 orchard {every fast} 80011 0.4}
    {{Pollen Orchard 3} 4003 32 orchard {every fast} 80011 0.4}
    {{Orchid Roofs 1} 7246 34 roofs {every short} 330006 0.45}
    {{Orchid Roofs 2} 8223 34 roofs {every short} 330006 0.45}
    {{Iris Lanes 1} 7208 36 mixed {every short fast} 230006 0.5}
    {{Iris Lanes 2} 9162 36 mixed {every short fast} 230006 0.5}
}
array set sbest {}
proc count {} { expr {5 + [llength $::streets]} }
proc streetOf {n} { lindex $::streets [expr {$n - 5}] }
proc levelName {n} { expr {$n < 5 ? [lindex $::levels $n 0] : [lindex [streetOf $n] 0]} }
proc levelMods {n} { expr {$n < 5 ? {} : [lindex [streetOf $n] 4]} }
proc levelTheme {n} { expr {$n < 5 ? 0 : [lindex [streetOf $n] 5]} }
proc levelIdea {n} {
    if {$n < 5} { return "Made by hand" }
    dict get {mixed "The town" roofs "Roofs" canal "The canal" orchard "The orchard"} [lindex [streetOf $n] 3]
}
proc done {n} { expr {$n < 5 ? [info exists ::best($n)] : [info exists ::sbest([expr {$n - 5}])]} }
proc stars {n} {
    if {$n < 5} { return [expr {[info exists ::best($n)] ? 3 : 0}] }
    expr {[info exists ::sbest([expr {$n - 5}])] ? [lindex $::sbest([expr {$n - 5}]) 1] : 0}
}
proc doneCount {} { set k 0; for {set n 0} {$n < [count]} {incr n} { if {[done $n]} { incr k } }; return $k }
# A level opens when one of the three before it is done.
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
proc playLevel {n} {
    set ::g(level) $n
    if {$n < 5} { start $n } else { runStart [streetOf $n]; set ::g(level) $n }
}
# The end of a street: the time, and the stars: one for the gate, one
# for 70 percent of the lamps, and one for each lamp.
proc streetDone {} {
    global g run toy sbest
    set g(state) streetclear; set toy(music) ""; sfx win
    set secs [format %.1f [expr {$g(frames) / 60.0}]]
    set s [expr {1 + ($run(lit) >= 0.7 * $run(lampsAll)) + ($run(lit) == $run(lampsAll))}]
    set i [expr {$g(level) - 5}]
    set new [expr {![info exists sbest($i)] || $s > [lindex $sbest($i) 1] || ($s == [lindex $sbest($i) 1] && $secs < [lindex $sbest($i) 0])}]
    if {$new} { set sbest($i) [list $secs $s] }
    save
    say "[lindex [streetOf $g(level)] 0] is lit" "Stars $s/3  $secs s  lamps $run(lit)/$run(lampsAll)   [expr {$toy(touch) ? "Tap: next" : "A: next"}]"
    set g(msgT) 0
    .nb.s0 itemconfigure pausemark -state hidden
}

# ---------------------------------------------------------------------
# Themes. Theme 0 is the dusk and the night of the levels made by hand.
# Each other theme turns the hue of each color of the two palettes by an
# angle of its seed and changes their saturation, and has a weather:
# rain, snow, fireflies, or none. `themeInk` checks the rules of
# contrast: the text and the gold of a lamp on the sky of the night, the
# cloak of the hero on the ground, and the edge of the ground on the
# hills behind it. A color that fails gets lighter until it passes.
# ---------------------------------------------------------------------
array set classicDusk [array get dusk]
array set classicNight [array get night]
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
proc turn {c dh ds} { lassign [rgb2hsl $c] h s l; hsl [expr {$h + $dh}] [expr {min(1.0, $s * $ds)}] $l }
proc lighter {c} { lassign [rgb2hsl $c] h s l; hsl $h $s [expr {min(0.95, $l + 0.04)}] }
proc themeInk {seed} {
    variable ::themeCache
    if {[info exists themeCache($seed)]} { return $themeCache($seed) }
    if {$seed == 0} {
        set t [dict create dusk [array get ::classicDusk] night [array get ::classicNight] weather none water #2b3f74 hue 0]
        return [set themeCache($seed) $t]
    }
    set r [expr {($seed * 48271) % 2147483647}]
    set u {}
    for {set k 0} {$k < 3} {incr k} { set r [expr {($r * 48271) % 2147483647}]; lappend u [expr {$r / 2147483647.0}] }
    lassign $u a b c
    set dh [expr {$a * 360}]; set ds [expr {0.7 + $b * 0.6}]
    set d {}; set n {}
    foreach k [array names ::classicDusk] { dict set d $k [turn $::classicDusk($k) $dh $ds] }
    foreach k [array names ::classicNight] { dict set n $k [turn $::classicNight($k) $dh $ds] }
    foreach {k on want} {edge hill2 1.6 ground sky3 1.3} {
        while {[contrast [dict get $n $k] [dict get $n $on]] < $want && [lindex [rgb2hsl [dict get $n $k]] 2] < 0.9} {
            dict set n $k [lighter [dict get $n $k]]; dict set d $k [lighter [dict get $d $k]]
        }
    }
    set t [dict create dusk $d night $n weather [lindex {none rain snow fireflies} [expr {int($c * 4)}]] \
        water [turn #2b3f74 [expr {$dh / 3}] 1.0] hue [expr {fmod(250 + $dh, 360)}]]
    set themeCache($seed) $t
}
# The rules of contrast of a theme, for the tests: 1 when each passes.
proc themeOk {seed} {
    set t [themeInk $seed]
    set n [dict get $t night]
    expr {[contrast #f6ecd6 [dict get $n sky0]] >= 4.5 && [contrast #ffd27a [dict get $n sky1]] >= 6 &&
          [contrast #4a86a8 [dict get $n ground]] >= 2.5 && [contrast [dict get $n edge] [dict get $n hill2]] >= 1.6}
}
proc themeName {seed} {
    if {$seed == 0} { return "Classic" }
    set t [themeInk $seed]
    set names {Ember Amber Pollen Moss Mint Jade Lagoon Harbor Iris Violet Orchid Rose}
    set w [dict get {none "" rain ", rain" snow ", snow" fireflies ", fireflies"} [dict get $t weather]]
    return "[lindex $names [expr {int([dict get $t hue] / 30) % 12}]]$w"
}
proc useTheme {seed} {
    global dusk night ink
    set t [themeInk $seed]
    array set dusk [dict get $t dusk]
    array set night [dict get $t night]
    set ink(water) [dict get $t water]
    set ::weather [dict get $t weather]
}
set weather none
# The weather: 16 drops, flakes, or fireflies over the street.
proc weatherTick {c} {
    global weather g
    if {$weather eq "none"} { $c delete wx; return }
    if {![llength [$c find withtag wx]]} {
        for {set k 0} {$k < 16} {incr k} {
            set x [expr {($k * 131) % 472}]; set y [expr {($k * 53) % 200}]
            switch $weather {
                rain { $c create line $x $y [expr {$x - 2}] [expr {$y + 7}] -fill #8fa6d8 -tags wx }
                snow { $c create oval $x $y [expr {$x + 3}] [expr {$y + 3}] -width 0 -fill #e8ecff -tags wx }
                fireflies { $c create oval $x [expr {$y / 2 + 100}] [expr {$x + 3}] [expr {$y / 2 + 103}] -width 0 -fill #d8ff7a -tags wx }
            }
        }
    }
    set k 0
    foreach id [$c find withtag wx] {
        lassign [$c coords $id] x y
        switch $weather {
            rain { set dx -1.5; set dy 6 }
            snow { set dx [expr {sin(($g(frames) + $k * 20) / 25.0) * 0.5}]; set dy 0.8 }
            fireflies { set dx [expr {sin(($g(frames) + $k * 37) / 31.0) * 0.6}]; set dy [expr {cos(($g(frames) + $k * 23) / 27.0) * 0.4}] }
        }
        if {$y > 232 || $x < -4} { $c move $id [expr {fmod($k * 131 + $g(frames) * 7, 472) + 30 - $x}] [expr {-$y - ($k * 37) % 60}] } else { $c move $id $dx $dy }
        incr k
    }
    $c raise wx
}

title
tick
