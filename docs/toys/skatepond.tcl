# title: Skate Pond
# widget: listbox
# page: docs/widgets/listbox.md
# pitch: A sliding puzzle on a frozen pond. The listbox is your bag: pick up a plank or a pick on the ice, select it, and use it.
# order: 2

# Skate Pond. A push sends the skater over the ice until something stops
# it: a snowbank, a rock, or a patch of snow. Open water ends the run.
# Reach the flag. The listbox on the right is the bag: a plank on the ice
# goes in it, and A lays the selected plank on the water in front of
# you. A pick breaks the rock in front of you. B takes back a move.
# Each level has three stars: the flag, the flag within par, and each
# snowflake on the way.
#
# Touch. The game reads its canvas itself (toy(direct) tells the host
# that it needs no touch buttons): a swipe pushes, a tap on a square
# skates there by the shortest chain of pushes that a search over the
# slides finds, and a tap on the skater, or on the water or the rock in
# front of it, uses the item of the bag. A tap that misses a square where
# the skater can stop goes to the nearest such square within one square.
# Undo and Restart are labels of the side panel. In a tall window the
# side panel goes under the pond.
#
# The ponds. The seven ponds of `levels` are made by hand. The ponds of
# `gens` come from a generator with a seed (see "The generator" below),
# and a solver proves each one before the game offers it. The title
# gives Continue (the first open pond that is not done) and the picker
# of all ponds, where "New set" makes eight more from new seeds. A pond
# opens when one of the three ponds before it is done.

array set toy {sfx {} music title save {} calm 0 direct 1 orient any}
if {![info exists toy(touch)]} { set toy(touch) [expr {[catch {tk touchscreen} t] ? 0 : $t}] }
set toy(help) "Swipe to push. Tap a square to skate there."
proc sfx {name} { lappend ::toy(sfx) $name }
set T 28; set COLS 12; set ROWS 9

# The levels, checked with a solver: each one has a way to the flag.
set levels {
    {"First Ice" 2 {
        ############
        #S........##
        #.........##
        #.........##
        #.........##
        #.........##
        #.........##
        #........F##
        ############
    }}
    {"Snow Stops" 2 {
        ############
        #S....=....#
        #..........#
        #..........#
        #..........#
        #.....F....#
        #..........#
        #..........#
        ############
    }}
    {"Thin Spot" 3 {
        ############
        #S.......#.#
        #..........#
        #.ooooo....#
        #.........##
        #*.#.......#
        #..........#
        #......#..F#
        ############
    }}
    {"A Plank" 6 {
        ############
        #S..P....#.#
        #........#.#
        #.......=#.#
        #oooooooo#.#
        #..........#
        #.*.....=..#
        #F.........#
        ############
    }}
    {"The Pick" 6 {
        ############
        #S..K...#..#
        #.##.......#
        #..........#
        #......#...#
        #..*.......#
        #RRRRRRRRRR#
        #....F.....#
        ############
    }}
    {"Crossing" 5 {
        ############
        #S......P.R#
        #..........#
        #.#......=.#
        #oooooooooo#
        #........*.#
        #....#.....#
        #.....F....#
        ############
    }}
    {"Long Night" 7 {
        ############
        #S.#......P#
        #.......#..#
        #=...#.....#
        #..........#
        #.#..*....=#
        #oooooooooo#
        #RRRRRRRRRF#
        ############
    }}
}

set ink(bg) #0f1b2d; set ink(panel) #14233a; set ink(text) #eef5fb; set ink(dim) #8fa9c4
set ink(ice) #d4ebf7; set ink(ice2) #c6e2f2; set ink(crack) #a9cde4; set ink(snow) #f6fafd
set ink(shadow) #9dbad2; set ink(rock) #6f7d90; set ink(rock2) #9aa8ba; set ink(water) #1b3a66
set ink(red) #e5484d; set ink(gold) #ffc93c; set ink(flake) #3f8fd8

ztk::style add {
    Listbox { background-color: #14233a; color: #eef5fb; border: 1px solid #2c4566; border-radius: 6px; }
}
. configure -background $ink(bg)
canvas .c -width [expr {$T * $COLS}] -height [expr {$T * $ROWS}] -background $ink(bg) -highlightthickness 0
frame .side -background $ink(bg)
label .side.name -background $ink(bg) -foreground $ink(text) -font {TkFixedFont 9 bold} -anchor w -justify left
label .side.moves -background $ink(bg) -foreground $ink(dim) -font {TkFixedFont 9 bold} -anchor w
label .side.stars -background $ink(bg) -foreground $ink(gold) -font {TkFixedFont 10 bold} -anchor w
label .side.bagT -text "BAG" -background $ink(bg) -foreground $ink(dim) -font {TkFixedFont 9 bold} -anchor w
listbox .side.bag -height 4 -width 12 -activestyle none -font {TkFixedFont 10 bold} -exportselection 0 \
    -selectbackground $ink(gold) -selectforeground $ink(bg) -highlightthickness 0
label .side.hint -background $ink(bg) -foreground $ink(dim) -font {TkFixedFont 8} -anchor nw -justify left
# Undo and Restart: labels that a tap or a click works.
frame .side.act -background $ink(bg)
foreach {w text cmd} {undo "Undo" {toy_input b press} again "Restart" {toy_input start press}} {
    label .side.act.$w -text $text -background #1d3150 -foreground $ink(text) -font {TkFixedFont 9 bold} -padx 4 -pady 6
    bind .side.act.$w <ButtonPress-1> $cmd
    pack .side.act.$w -side left -fill x -expand 1 -padx 1
}
pack .side.name .side.moves .side.stars .side.bagT -fill x
pack .side.bag -fill x -pady {2 6}
pack .side.act -side bottom -fill x
pack .side.hint -fill both -expand 1
# The layout: the side panel right of the pond, or under it in a tall
# window (a phone held upright).
proc layout {} {
    set tall [expr {[winfo height .] > [winfo width .] * 1.15}]
    if {[info exists ::tall] && $::tall == $tall} return
    set ::tall $tall
    if {$tall} {
        pack .c -side top -padx 6 -pady {9 4}
        pack .side -side top -fill both -expand 1 -pady {0 9} -padx 6
    } else {
        pack .c -side left -padx {6 4} -pady 9
        pack .side -side left -fill both -expand 1 -pady 9 -padx {0 6}
    }
}
layout
bind . <Configure> {+if {"%W" eq "."} layout}
bind .side.bag <<ListboxSelect>> hint

array set g {state title level 0 pick 0 unlocked 1 frames 0 moves 0 shake 0 dead 0 card 0 sel 0 page 0}
# The seeds of the ponds of "New set", and the next seed of it.
set extra {}
set nextSeed 900001
set cardseq 0
array set stars {}
array set sk {x 1 y 1 dx 0 dy 1 px 0 py 0 fx 0 fy 0 t 1 n 1 sx 1 sy 1 queue {} route {}}
set undo {}
set parts {}

proc toy_restore {data} {
    global g stars
    if {[catch {dict get $data unlocked} u]} return
    set g(unlocked) [expr {max(1, $u)}]
    if {![catch {dict get $data stars} s]} { array set stars $s }
    if {![catch {dict get $data extra} e]} { set ::extra [lmap x $e { if {![string is integer -strict $x]} continue; set x }] }
    if {![catch {dict get $data next} e] && [string is integer -strict $e]} { set ::nextSeed $e }
    title
}
proc save {} { set ::toy(save) [list unlocked $::g(unlocked) stars [array get ::stars] extra $::extra next $::nextSeed]; catch {ztk::game save skatepond $::toy(save)} }

proc tile {x y} { lindex $::grid $y $x }
proc setTile {x y c} { lset ::grid $y $x $c }

proc toy_input {key state} {
    global g sk
    if {$state ne "press"} return
    switch $g(state) {
        title {
            switch $key {
                a - start { sfx start; start [continueAt] }
                left - right - down { sfx move; picker [continueAt] }
            }
        }
        pick {
            switch $key {
                left { pickMove -1 } right { pickMove 1 } up { pickMove -4 } down { pickMove 4 }
                a - start { pickPlay $g(sel) }
                b { title }
            }
        }
        play {
            switch $key {
                up - down - left - right {
                    # A press during a slide waits for its end (the buffer).
                    set sk(route) {}; aim {}
                    if {$sk(t) < 1} { set sk(queue) $key } else { push $key }
                }
                a { use }
                b { set sk(route) {}; aim {}; back }
                start { start $g(level) }
            }
        }
        clear {
            if {$key in {a start}} {
                set n [continueAt]
                if {[isOpen [expr {$g(level) + 1}]] && $g(level) + 1 < [count]} { set n [expr {$g(level) + 1}] }
                sfx start; start $n
            } elseif {$key eq "b"} { start $g(level) }
        }
    }
}

# Draws the pond of the level.
proc pond {} {
    global grid T COLS ROWS ink
    .c delete all
    for {set y 0} {$y < $ROWS} {incr y} {
        for {set x 0} {$x < $COLS} {incr x} {
            set x0 [expr {$x * $T}]; set y0 [expr {$y * $T}]; set x1 [expr {$x0 + $T}]; set y1 [expr {$y0 + $T}]
            set c [tile $x $y]
            set ice [expr {($x + $y) % 2 ? $ink(ice) : $ink(ice2)}]
            .c create rectangle $x0 $y0 $x1 $y1 -width 0 -fill $ice -tags "ice t$x,$y"
            if {($x * 7 + $y * 3) % 5 == 0} { .c create line [expr {$x0 + 5}] [expr {$y0 + 9}] [expr {$x0 + 14}] [expr {$y0 + 6}] [expr {$x0 + 20}] [expr {$y0 + 12}] -fill $ink(crack) -tags "t$x,$y" }
            switch $c {
                # {
                    .c create rectangle $x0 $y0 $x1 $y1 -width 0 -fill $ink(snow) -tags "t$x,$y"
                    .c create rectangle $x0 [expr {$y1 - 5}] $x1 $y1 -width 0 -fill $ink(shadow) -tags "t$x,$y"
                }
                o { water $x $y }
                = {
                    .c create rectangle [expr {$x0 + 2}] [expr {$y0 + 2}] [expr {$x1 - 2}] [expr {$y1 - 2}] -width 0 -fill $ink(snow) -tags "t$x,$y"
                    foreach {a b} {7 8 16 12 10 19 20 21} { .c create rectangle [expr {$x0 + $a}] [expr {$y0 + $b}] [expr {$x0 + $a + 2}] [expr {$y0 + $b + 2}] -width 0 -fill $ink(shadow) -tags "t$x,$y" }
                }
                R { rock $x $y }
                F {
                    .c create line [expr {$x0 + 9}] [expr {$y0 + 4}] [expr {$x0 + 9}] [expr {$y1 - 3}] -fill #3a4a60 -width 2 -tags "t$x,$y"
                    .c create polygon [expr {$x0 + 10}] [expr {$y0 + 4}] [expr {$x0 + 23}] [expr {$y0 + 9}] [expr {$x0 + 10}] [expr {$y0 + 14}] -fill $ink(red) -width 0 -tags "flag t$x,$y"
                    if {"flakes" in $::mods && $::flakes < [flakeTotal]} { .c itemconfigure flag -fill $ink(shadow) }
                    .c create oval [expr {$x0 + 5}] [expr {$y1 - 5}] [expr {$x0 + 14}] [expr {$y1 - 2}] -width 0 -fill $ink(shadow) -tags "t$x,$y"
                }
                * { flake $x $y }
                - {
                    .c create rectangle $x0 $y0 $x1 $y1 -width 0 -fill $ink(thin) -tags "t$x,$y"
                    .c create line [expr {$x0 + 4}] [expr {$y0 + 6}] [expr {$x0 + 14}] [expr {$y0 + 14}] [expr {$x0 + 24}] [expr {$y0 + 9}] -fill $ink(crackT) -width 2 -tags "t$x,$y"
                    .c create line [expr {$x0 + 14}] [expr {$y0 + 14}] [expr {$x0 + 12}] [expr {$y0 + 25}] -fill $ink(crackT) -width 2 -tags "t$x,$y"
                }
                P { .c create rectangle [expr {$x0 + 5}] [expr {$y0 + 11}] [expr {$x1 - 5}] [expr {$y0 + 17}] -fill #a8743c -outline #6e4a22 -tags "item t$x,$y" }
                K {
                    .c create line [expr {$x0 + 14}] [expr {$y0 + 8}] [expr {$x0 + 14}] [expr {$y1 - 6}] -fill #6e4a22 -width 3 -tags "item t$x,$y"
                    .c create line [expr {$x0 + 6}] [expr {$y0 + 10}] [expr {$x0 + 14}] [expr {$y0 + 7}] [expr {$x0 + 22}] [expr {$y0 + 10}] -fill #5c6b7e -width 3 -tags "item t$x,$y"
                }
            }
        }
    }
    # The skater: skates, a coat, a scarf, and a face.
    .c create rectangle 0 0 1 1 -width 0 -fill $ink(coat) -tags "sk skcoat"
    .c create rectangle 0 0 1 1 -width 0 -fill $ink(scarf) -tags "sk skscarf"
    .c create rectangle 0 0 1 1 -width 0 -fill $ink(scarf) -tags "sk sktail"
    .c create oval 0 0 1 1 -width 0 -fill #f2d2ac -tags "sk skface"
    .c create rectangle 0 0 1 1 -width 0 -fill #c9d4e0 -tags "sk skblade"
    for {set k 0} {$k < 16} {incr k} { .c create rectangle -9 -9 -8 -8 -width 0 -fill white -tags "part p$k" }
    .c create rectangle 40 86 296 168 -width 2 -outline #2c4566 -fill $ink(bg) -state hidden -tags msgbox
    .c create text [expr {$COLS * $T / 2}] [expr {$ROWS * $T / 2 - 12}] -fill $ink(text) -font {TkFixedFont 16 bold} -tags msg
    .c create text [expr {$COLS * $T / 2}] [expr {$ROWS * $T / 2 + 16}] -fill $ink(dim) -font {TkFixedFont 9 bold} -tags msg2
    weather
}
proc water {x y} {
    global T ink
    set x0 [expr {$x * $T}]; set y0 [expr {$y * $T}]
    .c create rectangle $x0 $y0 [expr {$x0 + $T}] [expr {$y0 + $T}] -width 0 -fill $ink(water) -tags "water t$x,$y"
    .c create line [expr {$x0 + 5}] [expr {$y0 + 10}] [expr {$x0 + 13}] [expr {$y0 + 10}] -fill #3f6aa8 -width 2 -tags "ripple t$x,$y"
    .c create line [expr {$x0 + 14}] [expr {$y0 + 19}] [expr {$x0 + 23}] [expr {$y0 + 19}] -fill #3f6aa8 -width 2 -tags "ripple t$x,$y"
}
proc rock {x y} {
    global T ink
    set x0 [expr {$x * $T}]; set y0 [expr {$y * $T}]
    .c create oval [expr {$x0 + 3}] [expr {$y0 + 6}] [expr {$x0 + 25}] [expr {$y0 + 26}] -width 0 -fill $ink(rock) -tags "rock t$x,$y"
    .c create oval [expr {$x0 + 7}] [expr {$y0 + 9}] [expr {$x0 + 15}] [expr {$y0 + 14}] -width 0 -fill $ink(rock2) -tags "rock t$x,$y"
}
proc flake {x y} {
    global T ink
    set cx [expr {$x * $T + 14}]; set cy [expr {$y * $T + 14}]
    foreach {a b} {0 7 6 4 6 -4} { .c create line [expr {$cx - $a}] [expr {$cy - $b}] [expr {$cx + $a}] [expr {$cy + $b}] -fill $ink(flake) -width 2 -tags "flake t$x,$y" }
}
# Puts plain ice on a tile.
proc clearTile {x y} {
    global T ink
    .c delete t$x,$y
    set x0 [expr {$x * $T}]; set y0 [expr {$y * $T}]
    .c create rectangle $x0 $y0 [expr {$x0 + $T}] [expr {$y0 + $T}] -width 0 -fill [expr {($x + $y) % 2 ? $ink(ice) : $ink(ice2)}] -tags "ice t$x,$y"
    .c lower t$x,$y sk
    .c lower t$x,$y part
}

proc start {n} {
    global g levels grid sk undo toy flakes bag mods
    array set g [list state play level $n moves 0 frames 0 dead 0]
    set toy(music) play
    lassign [levelData $n] name par rows mods theme
    useTheme $theme
    set grid {}
    set y 0
    foreach row $rows {
        set r [split $row ""]
        set x [lsearch $r S]
        if {$x >= 0} { set sk(x) $x; set sk(y) $y; lset r $x . }
        lappend grid $r
        incr y
    }
    array set sk {dx 0 dy 1 t 1 n 1 sx 1 sy 1 queue {} route {}}
    set sk(fx) $sk(x); set sk(fy) $sk(y)
    set undo {}; set flakes 0; set bag {}
    .side.bag delete 0 end
    pond
    side
    say $name [expr {[llength $mods] ? "Par $par   [join [lmap m $mods { dict get $::modName $m }] {, }]" : "Par $par"}]
    set g(card) [incr ::cardseq]
    after [expr {[llength $mods] ? 1800 : 900}] [list cardOff $g(card)]
}

# Hides the level card: at the first action of the player, or after a
# short time. The number makes sure an old timer does not hide the card
# of a later level.
proc cardOff {id} {
    global g
    if {$g(state) eq "play" && $g(card) == $id} { say "" ""; set g(card) 0 }
}

proc say {a b} {
    .c itemconfigure msg -text $a; .c itemconfigure msg2 -text $b
    .c itemconfigure msgbox -state [expr {$a eq "" && $b eq "" ? "hidden" : "normal"}]
    .c delete msgstar
}
# Three stars on the canvas: gold for each one that you got.
proc stars {x y n tag} {
    for {set k 0} {$k < 3} {incr k} {
        set cx [expr {$x + ($k - 1) * 26}]; set pts {}
        for {set i 0} {$i < 10} {incr i} {
            set r [expr {$i % 2 ? 4.5 : 11}]; set a [expr {-1.5708 + $i * 0.6283}]
            lappend pts [expr {$cx + $r * cos($a)}] [expr {$y + $r * sin($a)}]
        }
        .c create polygon {*}$pts -fill [expr {$k < $n ? "#ffc93c" : "#2c4566"}] -outline [expr {$k < $n ? "#ffe08a" : "#4a6a90"}] -tags $tag
    }
}

# The labels and the hint of the side panel.
proc side {} {
    global g levels flakes mods
    lassign [levelData $g(level)] name par rows
    .side.name configure -text "[expr {$g(level) + 1}]. $name"
    .side.moves configure -text "MOVES $g(moves)  [expr {"limit" in $mods ? "LIMIT" : "PAR"}] $par"
    set total [regexp -all {\*} [join $rows ""]]
    .side.stars configure -text [expr {$total ? "FLAKES $flakes/$total" : ""}]
    hint
}
proc hint {} {
    set i [.side.bag curselection]
    if {$i eq ""} {
        .side.hint configure -text [expr {$::toy(touch) ? "Swipe: push\nTap: skate there" : "Arrows: push\nB: undo\nEnter: restart"}]
    } elseif {$::toy(touch)} {
        set item [.side.bag get $i]
        .side.hint configure -text [expr {$item eq "Plank" ? "Tap the water\nin front: plank" : "Tap the rock\nin front: break"}]
    } else {
        set item [.side.bag get $i]
        .side.hint configure -text [expr {$item eq "Plank" ? "A: lay the plank\non the water\nin front of you." : "A: break the rock\nin front of you."}]
    }
}

# A push: the skater slides to the first stop. The slide is a tween with
# an ease-out, so a long slide is fast and settles at the end.
proc push {dir} {
    global sk grid g undo flakes bag
    if {$g(card)} { cardOff $g(card) }
    lassign [dict get {up {0 -1} down {0 1} left {-1 0} right {1 0}} $dir] dx dy
    set sk(dx) $dx; set sk(dy) $dy
    set x $sk(x); set y $sk(y); set dist 0; set end stop
    set pend 0; set crack {}
    while 1 {
        set nx [expr {$x + $dx}]; set ny [expr {$y + $dy}]
        set c [tile $nx $ny]
        if {$c in {# R}} break
        # Thin ice cracks into water behind the skater.
        if {[tile $x $y] eq "-"} { lappend crack $x $y }
        set x $nx; set y $ny; incr dist
        if {$c eq "*"} { incr pend }
        if {$c eq "o"} { set end water; break }
        if {$c eq "="} { set end snow; break }
        # With the modifier flakes, the flag stops the skater only when
        # each snowflake is taken.
        if {$c eq "F" && ("flakes" ni $::mods || $flakes + $pend == [flakeTotal])} { set end flag; break }
    }
    if {$dist == 0} {
        # A push into a wall turns the skater and bumps.
        set sk(sx) 1.25; set sk(sy) 0.8; sfx bump; return
    }
    lappend undo [list $sk(x) $sk(y) $grid $flakes $bag $g(moves)]
    incr g(moves)
    set sk(fx) $sk(x); set sk(fy) $sk(y); set sk(x) $x; set sk(y) $y
    set sk(t) 0; set sk(n) [expr {max(7, min(26, 5 + $dist * 3))}]; set sk(end) $end
    set sk(crack) $crack
    sfx slide
    side
}
proc flakeTotal {} { regexp -all {\*} [join [lindex [levelData $::g(level)] 2] ""] }

# The tiles that the skater crossed: snowflakes and items.
proc crossed {x y} {
    global flakes bag
    set c [tile $x $y]
    if {$c eq "*"} { setTile $x $y .; clearTile $x $y; incr flakes; sfx pickup; burst [expr {$x * $::T + 14}] [expr {$y * $::T + 14}] 8 #7ec8ff; side }
    if {$c in {P K}} {
        setTile $x $y .; clearTile $x $y
        set name [expr {$c eq "P" ? "Plank" : "Pick"}]
        lappend bag $c
        .side.bag insert end $name
        .side.bag itemconfigure end -foreground [expr {$c eq "P" ? "#e0a86a" : "#b8c6d8"}]
        .side.bag selection clear 0 end
        .side.bag selection set end
        .side.bag see end
        sfx pickup; burst [expr {$x * $::T + 14}] [expr {$y * $::T + 14}] 8 #ffc93c
        hint
    }
}

proc use {} {
    global sk bag grid g undo flakes
    if {$g(card)} { cardOff $g(card) }
    set i [.side.bag curselection]
    if {$i eq "" || $sk(t) < 1} { sfx bump; return }
    set item [lindex $bag $i]
    set x [expr {$sk(x) + $sk(dx)}]; set y [expr {$sk(y) + $sk(dy)}]
    set c [tile $x $y]
    if {($item eq "P" && $c ne "o") || ($item eq "K" && $c ne "R")} {
        set ::g(shake) 4; sfx bump
        .side.hint configure -text [expr {$item eq "P" ? "Face open water\nto lay the plank." : "Face a rock\nto break it."}]
        return
    }
    lappend undo [list $sk(x) $sk(y) $grid $flakes $bag $g(moves)]
    incr g(moves)
    setTile $x $y .; clearTile $x $y
    if {$item eq "P"} {
        .c create rectangle [expr {$x * $::T + 1}] [expr {$y * $::T + 4}] [expr {$x * $::T + 27}] [expr {$y * $::T + 24}] -fill #a8743c -outline #6e4a22 -tags "t$x,$y"
        .c lower t$x,$y sk
        sfx land
    } else { sfx crash; set g(shake) 6; burst [expr {$x * $::T + 14}] [expr {$y * $::T + 14}] 12 #9aa8ba }
    set bag [lreplace $bag $i $i]
    .side.bag delete $i
    if {[llength $bag]} { .side.bag selection set 0 }
    side
}

proc back {} {
    global undo sk grid flakes bag g
    if {![llength $undo] || $sk(t) < 1} return
    lassign [lindex $undo end] sk(x) sk(y) grid flakes bag g(moves)
    set undo [lrange $undo 0 end-1]
    set sk(fx) $sk(x); set sk(fy) $sk(y)
    pond
    .side.bag delete 0 end
    foreach c $bag { .side.bag insert end [expr {$c eq "P" ? "Plank" : "Pick"}]; .side.bag itemconfigure end -foreground [expr {$c eq "P" ? "#e0a86a" : "#b8c6d8"}] }
    if {[llength $bag]} { .side.bag selection set 0 }
    set g(dead) 0; set g(state) play
    say "" ""; sfx undo; side
}

proc burst {x y n color} {
    global parts
    for {set k 0} {$k < $n} {incr k} {
        set a [expr {[ztk::game random] * 6.283}]; set s [expr {0.5 + [ztk::game random] * 1.6}]
        lappend parts [list $x $y [expr {cos($a) * $s}] [expr {sin($a) * $s}] [expr {18 + int([ztk::game random] * 14)}] $color]
    }
    set parts [lrange $parts end-15 end]
}

proc tick {} {
    global g sk T
    # The loop of ztk::game calls tick at each step (the end of the file).
    incr g(frames)
    if {$g(state) eq "title"} { titleTick; draw; return }
    if {$sk(t) < 1} {
        set before [expr {int(($sk(fx) + ($sk(x) - $sk(fx)) * [easeOut $sk(t)]) + 0.5)}],[expr {int(($sk(fy) + ($sk(y) - $sk(fy)) * [easeOut $sk(t)]) + 0.5)}]
        set sk(t) [expr {min(1.0, $sk(t) + 1.0 / $sk(n))}]
        set e [easeOut $sk(t)]
        set cx [expr {int(($sk(fx) + ($sk(x) - $sk(fx)) * $e) + 0.5)}]; set cy [expr {int(($sk(fy) + ($sk(y) - $sk(fy)) * $e) + 0.5)}]
        # Each tile on the way: pick up what is on it.
        lassign [split $before ,] bx by
        while {$bx != $cx || $by != $cy} {
            if {$bx != $cx} { incr bx [expr {$cx > $bx ? 1 : -1}] } else { incr by [expr {$cy > $by ? 1 : -1}] }
            crossed $bx $by
        }
        if {$g(frames) % 2 == 0} { burst [expr {($sk(fx) + ($sk(x) - $sk(fx)) * $e) * $T + 14}] [expr {($sk(fy) + ($sk(y) - $sk(fy)) * $e) * $T + 24}] 1 #ffffff }
        if {$sk(t) >= 1} { arrive }
    } elseif {$sk(queue) ne "" && $g(state) eq "play"} {
        set k $sk(queue); set sk(queue) {}; push $k
    } elseif {[llength $sk(route)] && $g(state) eq "play"} {
        set k [lindex $sk(route) 0]; set sk(route) [lrange $sk(route) 1 end]; push $k
        if {![llength $sk(route)]} { after 300 {aim {}} }
    }
    if {$g(state) eq "dead" && [incr g(dead)] > 50} { back }
    draw
}
proc easeOut {t} { expr {1 - pow(1 - $t, 3)} }

proc arrive {} {
    global sk g T levels stars toy mods
    foreach {x y} $sk(crack) {
        setTile $x $y o; .c delete t$x,$y; water $x $y; .c lower t$x,$y sk
        burst [expr {$x * $T + 14}] [expr {$y * $T + 14}] 6 $::ink(thin)
    }
    if {[llength $sk(crack)]} { sfx crash }
    set sk(crack) {}
    if {"flakes" in $mods && $::flakes == [flakeTotal]} { .c itemconfigure flag -fill $::ink(red) }
    # With the modifier limit, par is the most moves.
    if {"limit" in $mods && $sk(end) ne "flag" && $sk(end) ne "water" && $g(moves) >= [lindex [levelData $g(level)] 1]} {
        set g(state) dead; set g(dead) 0; set sk(queue) {}; set sk(route) {}
        sfx hurt; say "Out of moves" "The run goes back one move"
        return
    }
    switch $sk(end) {
        stop { set sk(sx) [expr {$sk(dx) ? 0.75 : 1.25}]; set sk(sy) [expr {$sk(dy) ? 0.75 : 1.2}]; sfx bump; set g(shake) 3 }
        snow { set sk(sx) 1.15; set sk(sy) 0.85; sfx land; burst [expr {$sk(x) * $T + 14}] [expr {$sk(y) * $T + 22}] 8 #f6fafd }
        water {
            set g(state) dead; set g(dead) 0; set sk(queue) {}
            sfx hurt; set g(shake) 8
            burst [expr {$sk(x) * $T + 14}] [expr {$sk(y) * $T + 14}] 14 #7ec8ff
            say "Splash" "The run goes back one move"
        }
        flag {
            set lvl $g(level)
            lassign [levelData $lvl] name par rows
            set total [regexp -all {\*} [join $rows ""]]
            set got [expr {1 + ($g(moves) <= $par) + ($::flakes == $total)}]
            set id [levelId $lvl]
            if {![info exists stars($id)] || $got > $stars($id)} { set stars($id) $got }
            set g(unlocked) [expr {max($g(unlocked), $lvl + 2)}]
            save
            set g(state) clear; set toy(music) ""; sfx win
            burst [expr {$sk(x) * $T + 14}] [expr {$sk(y) * $T + 10}] 16 #ffc93c
            say "" "$g(moves) moves, [expr {"limit" in $mods ? "limit" : "par"}] $par\n[expr {$::toy(touch) ? "Tap: next   Left side: again" : "A: next    B: again"}]"
            .c itemconfigure msgbox -state normal
            stars 168 114 $got msgstar
        }
    }
}

# Moves the skater and the particles to the state of the frame.
proc draw {} {
    global sk g T parts
    set e [easeOut $sk(t)]
    set ox 0; set oy 0
    if {$g(shake) > 0} { if {!$::toy(calm)} { set ox [expr {([ztk::game random] - 0.5) * $g(shake)}]; set oy [expr {([ztk::game random] - 0.5) * $g(shake)}] }; incr g(shake) -1 }
    set x [expr {($sk(fx) + ($sk(x) - $sk(fx)) * $e) * $T + 14 + $ox}]
    set y [expr {($sk(fy) + ($sk(y) - $sk(fy)) * $e) * $T + 25 + $oy}]
    if {$g(state) eq "dead"} { set y [expr {$y + min(10, $g(dead) / 3)}] }
    set sk(sx) [expr {$sk(sx) + (1 - $sk(sx)) * 0.2}]
    set sk(sy) [expr {$sk(sy) + (1 - $sk(sy)) * 0.2}]
    set w [expr {7 * $sk(sx)}]; set h [expr {20 * $sk(sy)}]
    # The skater leans into the slide.
    set lean [expr {$sk(t) < 1 ? $sk(dx) * 3 : 0}]
    .c coords skblade [expr {$x - $w - 1}] [expr {$y - 1}] [expr {$x + $w + 1}] $y
    .c coords skcoat [expr {$x - $w + $lean / 2}] [expr {$y - $h * 0.68}] [expr {$x + $w + $lean / 2}] [expr {$y - 2}]
    .c coords skscarf [expr {$x - $w + $lean}] [expr {$y - $h * 0.72}] [expr {$x + $w + $lean}] [expr {$y - $h * 0.6}]
    set tail [expr {$sk(t) < 1 ? -$sk(dx) * 9 : -3}]
    set wave [expr {sin($g(frames) * 0.4) * 2}]
    .c coords sktail [expr {$x + $lean + min(0, $tail)}] [expr {$y - $h * 0.72 + $wave}] [expr {$x + $lean + max(0, $tail)}] [expr {$y - $h * 0.62 + $wave}]
    .c coords skface [expr {$x - 5 + $lean}] [expr {$y - $h - 2}] [expr {$x + 5 + $lean}] [expr {$y - $h * 0.66}]
    set keep {}; set k 0
    foreach p $parts {
        lassign $p px py vx vy life color
        if {[incr life -1] <= 0 || $k >= 16} continue
        set px [expr {$px + $vx}]; set py [expr {$py + $vy}]; set vx [expr {$vx * 0.93}]; set vy [expr {$vy * 0.93}]
        .c coords p$k $px $py [expr {$px + 2}] [expr {$py + 2}]
        .c itemconfigure p$k -fill $color
        lappend keep [list $px $py $vx $vy $life $color]
        incr k
    }
    for {} {$k < 16} {incr k} { .c coords p$k -9 -9 -8 -8 }
    set parts $keep
    weatherTick
    if {$g(frames) % 30 == 0} { .c move ripple [expr {$g(frames) % 60 ? 2 : -2}] 0 }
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
# The title: the first pond, the skater on a loop, and Continue.
proc title {} {
    global g toy ink grid stars
    set g(state) title; set toy(music) title
    useTheme 0
    set ::mods {}
    set grid {}
    foreach row [lindex $::levels 0 2] { lappend grid [split [string map {S . F . o .} $row] ""] }
    pond
    .side.bag delete 0 end
    .c create rectangle 30 40 306 196 -width 0 -fill $ink(bg) -tags title
    .c create text 168 68 -text "SKATE POND" -fill $ink(text) -font {TkFixedFont 22 bold} -tags title
    set n [continueAt]
    set name [lindex [levelData $n] 0]
    .c create text 168 102 -text "Continue: [expr {$n + 1}]. $name" -fill $ink(text) -font {TkFixedFont 11 bold} -tags title
    set s [expr {[info exists stars([levelId $n])] ? $stars([levelId $n]) : 0}]
    stars 168 128 $s title
    .c create text 168 158 -text "[doneCount] of [count] ponds done" -fill $ink(dim) -font {TkFixedFont 9} -tags title
    .c create text 168 182 -text [expr {$toy(touch) ? "Tap here: skate   Tap a side: all ponds" : "A: skate      Right: all ponds"}] -fill $ink(dim) -font {TkFixedFont 9 bold} -tags "title blink"
    .c raise sk
    .side.name configure -text "Skate Pond"
    .side.moves configure -text "[expr {[openCount]}] of [count] ponds open"
    set total 0; foreach k [array names stars] { incr total $stars($k) }
    .side.stars configure -text "STARS $total/[expr {3 * [count]}]"
    .side.hint configure -text "Ice stops at\nsnow and rocks."
    array set ::sk {t 1 dx 1 dy 0 sx 1 sy 1 queue {} route {} crack {}}
}

# The picker: eight cards on a page, each with a map of its pond, its
# number, its stars, and the letters of its modifiers. Under the cards:
# the page before, "New set", and the next page. The side panel gives
# the selected pond: its name, theme, idea, modifiers, par, and code.
proc picker {{sel ""}} {
    global g
    set g(state) pick
    useTheme 0
    if {$sel ne ""} { set g(sel) [expr {max(0, min([count] - 1, $sel))}] }
    drawPicker
}
proc drawPicker {} {
    global g ink stars
    set g(page) [expr {$g(sel) / 8}]
    set pending {}
    .c delete all
    .c create rectangle 0 0 336 252 -width 0 -fill $ink(bg)
    set tile [dict create # #f6fafd = #f6fafd R #6f7d90 o #1b3a66 F #e5484d * #3f8fd8 P #a8743c K #5c6b7e S #24324a - #9ec4dc]
    for {set i 0} {$i < 8} {incr i} {
        set n [expr {$g(page) * 8 + $i}]
        if {$n >= [count]} break
        set x0 [expr {4 + ($i % 4) * 83}]; set y0 [expr {4 + ($i / 4) * 100}]
        set open [isOpen $n]
        .c create rectangle $x0 $y0 [expr {$x0 + 79}] [expr {$y0 + 96}] -fill [expr {$open ? "#1d3150" : "#122036"}] \
            -outline [expr {$n == $g(sel) ? "#ffc93c" : "#2c4566"}] -width [expr {$n == $g(sel) ? 3 : 1}]
        # A pond that is not made yet gets its map in a later frame, so
        # a new page shows at once.
        if {![info exists ::lvcache($n)]} {
            lappend pending $n
            .c create text [expr {$x0 + 40}] [expr {$y0 + 31}] -text "..." -fill "#8fa9c4" -font {TkFixedFont 10 bold}
            .c create text [expr {$x0 + 6}] [expr {$y0 + 70}] -anchor w -text [expr {$n + 1}] -fill "#eef5fb" -font {TkFixedFont 10 bold}
            continue
        }
        lassign [levelData $n] name par rows mods theme
        set tx [expr {$x0 + 4}]; set ty [expr {$y0 + 4}]
        .c create rectangle $tx $ty [expr {$tx + 72}] [expr {$ty + 54}] -width 0 -fill [dict get [themeInk $theme] ice]
        set y 0
        foreach r $rows {
            set x 0
            foreach c [split $r ""] {
                if {[dict exists $tile $c]} {
                    .c create rectangle [expr {$tx + $x * 6}] [expr {$ty + $y * 6}] [expr {$tx + $x * 6 + 6}] [expr {$ty + $y * 6 + 6}] -width 0 -fill [dict get $tile $c]
                }
                incr x
            }
            incr y
        }
        set s [expr {[info exists stars([levelId $n])] ? $stars([levelId $n]) : 0}]
        .c create text [expr {$x0 + 6}] [expr {$y0 + 70}] -anchor w -text [expr {$n + 1}] -fill "#eef5fb" -font {TkFixedFont 10 bold}
        miniStars .c [expr {$x0 + 76}] [expr {$y0 + 70}] $s
        .c create text [expr {$x0 + 6}] [expr {$y0 + 86}] -anchor w -text [join [lmap m $mods { string index [dict get $::modName $m] 0 }] " "] -fill "#8fa9c4" -font {TkFixedFont 8 bold}
        if {!$open} {
            .c create rectangle [expr {$x0 + 4}] [expr {$y0 + 4}] [expr {$x0 + 76}] [expr {$y0 + 18}] -width 0 -fill "#122036"
            .c create text [expr {$x0 + 40}] [expr {$y0 + 11}] -text "closed" -fill "#8fa9c4" -font {TkFixedFont 8 bold}
        }
    }
    set pages [expr {([count] + 7) / 8}]
    foreach {x0 x1 text} [list 4 56 "◀" 160 272 "New set" 280 332 "▶"] {
        .c create rectangle $x0 206 $x1 248 -fill "#1d3150" -outline "#2c4566"
        .c create text [expr {($x0 + $x1) / 2}] 227 -text $text -fill "#eef5fb" -font {TkFixedFont 10 bold}
    }
    .c create text 108 227 -text "[expr {$g(page) + 1}] / $pages" -fill "#8fa9c4" -font {TkFixedFont 10 bold}
    pickSide
    if {[llength $pending]} { after 1 [list pickFill $g(page) $pending] }
}
# Makes the ponds of a page one in each frame, then draws the page again.
proc pickFill {page pending} {
    if {$::g(state) ne "pick" || $::g(page) != $page} return
    levelData [lindex $pending 0]
    set pending [lrange $pending 1 end]
    if {[llength $pending]} { after 1 [list pickFill $page $pending] } else { drawPicker }
}
proc pickSide {} {
    global g stars
    set n $g(sel)
    lassign [levelData $n] name par rows mods theme
    .side.name configure -text "[expr {$n + 1}]. $name"
    .side.moves configure -text "PAR $par  [themeName $theme]"
    set s [expr {[info exists stars([levelId $n])] ? $stars([levelId $n]) : 0}]
    .side.stars configure -text "STARS $s/3"
    set lines [list "[levelIdea $n]  [levelCode $n]"]
    foreach m $mods { lappend lines [dict get $::modName $m] }
    if {![isOpen $n]} { lappend lines "Finish one of the\nthree ponds before." }
    .side.hint configure -text [join $lines \n]
}
proc pickMove {d} {
    global g
    set n [expr {$g(sel) + $d}]
    if {$n < 0 || $n >= [count]} { sfx bump; return }
    set g(sel) $n; sfx move; drawPicker
}
proc pickPlay {n} {
    if {![isOpen $n]} { sfx bump; set ::g(shake) 4; return }
    sfx start; start $n
}
# A tap in the picker: a card selects its pond, and a tap on the
# selected card, or any tap on a touch screen, plays it.
proc pickTap {x y} {
    global g
    if {$y > 204} {
        if {$x < 58} { pickMove -8 } elseif {$x > 278} { pickMove [expr {min(8, [count] - 1 - $g(sel))}] } elseif {$x > 158} { newSet }
        return
    }
    set col [expr {int(($x - 4) / 83)}]; set row [expr {int(($y - 4) / 100)}]
    if {$col < 0 || $col > 3 || $row < 0 || $row > 1} return
    set n [expr {$g(page) * 8 + $row * 4 + $col}]
    if {$n >= [count]} return
    if {$n == $g(sel) || $::toy(touch)} { set g(sel) $n; pickPlay $n } else { set g(sel) $n; sfx move; drawPicker }
}

proc titleTick {} {
    global sk g
    # A slow loop around the box of the title.
    set a [expr {$g(frames) * 0.02}]
    set sk(fx) [expr {5.5 + 4.6 * cos($a)}]; set sk(fy) [expr {3.6 + 3.5 * sin($a) * cos($a)}]
    set sk(x) $sk(fx); set sk(y) $sk(fy); set sk(t) 1
    set sk(dx) [expr {-sin($a) > 0 ? 1 : -1}]
    if {$g(frames) % 40 == 0} { .c itemconfigure blink -state [expr {$g(frames) % 80 ? "hidden" : "normal"}] }
}

# Touch and the pointer. A press, a move of 16 pixels or more, and a
# release: a swipe pushes in its way at once, and a press and a release
# with no such move is a tap.
array set ptr {x 0 y 0 swiped 0 down 0}
proc ptrPress {x y} {
    global ptr
    array set ptr [list x $x y $y swiped 0 down 1]
}
proc ptrMove {x y} {
    global ptr g
    if {!$ptr(down) || $ptr(swiped) || $g(state) ne "play"} return
    set dx [expr {$x - $ptr(x)}]; set dy [expr {$y - $ptr(y)}]
    if {hypot($dx, $dy) < 16} return
    set ptr(swiped) 1
    toy_input [expr {abs($dx) > abs($dy) ? ($dx > 0 ? "right" : "left") : ($dy > 0 ? "down" : "up")}] press
}
proc ptrRelease {x y} {
    global ptr
    if {!$ptr(down)} return
    set ptr(down) 0
    if {!$ptr(swiped) && hypot($x - $ptr(x), $y - $ptr(y)) < 16} { tap $x $y }
}
bind .c <ButtonPress-1> {ptrPress %x %y}
bind .c <B1-Motion> {ptrMove %x %y}
bind .c <ButtonRelease-1> {ptrRelease %x %y}

# Where a slide from x y in the way dir ends: {x y end}, with end stop,
# snow, water, or flag, as `push` finds it.
proc slide {x y dir} {
    lassign [dict get {up {0 -1} down {0 1} left {-1 0} right {1 0}} $dir] dx dy
    set end stop
    while 1 {
        set nx [expr {$x + $dx}]; set ny [expr {$y + $dy}]
        set c [tile $nx $ny]
        if {$c in {# R}} break
        set x $nx; set y $ny
        if {$c eq "o"} { set end water; break }
        if {$c eq "="} { set end snow; break }
        if {$c eq "F"} { set end flag; break }
    }
    list $x $y $end
}

# The squares where the skater can stop, each with its pushes from the
# square of the skater: a search by breadth over the slides of the pond
# as it is, so each way has the fewest pushes. A slide into the water is
# no way, and a way ends at the flag.
proc reach {} {
    global sk
    set from "$sk(x),$sk(y)"
    set way($from) {}
    set todo [list $from]
    while {[llength $todo]} {
        set next {}
        foreach p $todo {
            lassign [split $p ,] x y
            if {[tile $x $y] eq "F"} continue
            foreach dir {up down left right} {
                lassign [slide $x $y $dir] nx ny end
                set q "$nx,$ny"
                if {$end eq "water" || [info exists way($q)]} continue
                set way($q) [concat $way($p) $dir]
                lappend next $q
            }
        }
        set todo $next
    }
    array get way
}

# A tap on the pond. On the title and after the flag, the left third
# is Left (or B), the right third Right, and the middle A.
proc tap {x y} {
    global g sk T COLS bag
    set W [expr {$COLS * $T}]
    set third [expr {$x < $W / 3.0 ? "left" : $x > $W * 2 / 3.0 ? "right" : "middle"}]
    switch $g(state) {
        title { toy_input [expr {$third eq "middle" ? "a" : "right"}] press; return }
        pick { pickTap $x $y; return }
        clear { toy_input [expr {$third eq "left" ? "b" : "a"}] press; return }
        play {}
        default return
    }
    set tx [expr {int($x / $T)}]; set ty [expr {int($y / $T)}]
    # The skater, or the water or the rock in front of it: select the
    # item that fits and use it, as A does.
    set fx [expr {$sk(x) + $sk(dx)}]; set fy [expr {$sk(y) + $sk(dy)}]
    if {$sk(t) >= 1 && ![llength $sk(route)] && (($tx == $sk(x) && $ty == $sk(y)) || ($tx == $fx && $ty == $fy && [tile $fx $fy] in {o R}))} {
        set i [lsearch -exact $bag [expr {[tile $fx $fy] eq "R" ? "K" : "P"}]]
        if {$i >= 0} { .side.bag selection clear 0 end; .side.bag selection set $i; hint }
        aim [list $fx $fy] use
        toy_input a press
        return
    }
    array set way [reach]
    set here "$sk(x),$sk(y)"
    set target ""
    if {[info exists way($tx,$ty)] && "$tx,$ty" ne $here} {
        set target "$tx,$ty"
    } else {
        # The nearest square in reach, within one square of the tap.
        set best [expr {$T * 1.0}]
        foreach q [array names way] {
            if {$q eq $here} continue
            lassign [split $q ,] qx qy
            set d [expr {hypot(($qx + 0.5) * $T - $x, ($qy + 0.5) * $T - $y)}]
            if {$d < $best} { set best $d; set target $q }
        }
    }
    if {$target eq ""} { aim [list $tx $ty] none; sfx bump; return }
    set sk(route) $way($target); set sk(queue) {}
    aim [split $target ,] go
    if {$g(card)} { cardOff $g(card) }
}

# The mark of a tap: a gold ring on the square where the skater goes
# (go), a blue ring on the square of an item (use), or a red cross where
# no way goes (none).
proc aim {sq {kind go}} {
    global T
    .c delete aim
    if {$sq eq ""} return
    lassign $sq x y
    set x0 [expr {$x * $T + 2}]; set y0 [expr {$y * $T + 2}]; set x1 [expr {$x0 + $T - 4}]; set y1 [expr {$y0 + $T - 4}]
    if {$kind eq "none"} {
        .c create line $x0 $y0 $x1 $y1 -fill #e5484d -width 3 -tags aim
        .c create line $x0 $y1 $x1 $y0 -fill #e5484d -width 3 -tags aim
        after 400 {.c delete aim}
    } else {
        .c create rectangle $x0 $y0 $x1 $y1 -outline [expr {$kind eq "go" ? "#ffc93c" : "#2f7fd0"}] -width 3 -tags aim
        if {$kind eq "use"} { after 400 {.c delete aim} }
    }
    .c lower aim sk
}

# A host can set toy(touch) after the game starts: the texts change.
trace add variable toy(touch) write {apply {{args} { if {$::g(state) eq "title"} title else hint }}}


# ---------------------------------------------------------------------
# The generator of ponds. A level is a seed, a style, and a list of
# modifiers. `genPond` makes its rows from a stream of random numbers of
# the seed, and `solve` proves that the flag can be reached: a search by
# breadth over the states of the rules of the game (the square, the way
# the skater faces, the pond as it is, and the bag). A pond with no way,
# a way that is too short for its style, or a way that does not use the
# idea of its style is thrown away, and the next seed of its stream is
# tried. The shipped levels in `gens` were picked with tools/toys-curate.tcl
# from many such ponds.
#
# The styles: open (snowbanks and snow), rocks (a wall of rocks and a
# pick), water (a band of open water and a plank), maze (more snowbanks).
# The modifiers: thin (thin ice that cracks into water behind the
# skater), flakes (the flag stops the skater only when each snowflake
# is taken), limit (more moves than par end the try).
# ---------------------------------------------------------------------

namespace eval gen {
    variable rs 1
}
proc gen::seed {n} { variable rs; set rs [expr {($n * 2654435761 + 12345) % 2147483648}]; if {$rs == 0} { set rs 1 } }
proc gen::rnd {} {
    variable rs
    set rs [expr {($rs * 1103515245 + 12345) % 2147483648}]
    expr {$rs / 2147483648.0}
}
proc gen::pick {n} { expr {int([rnd] * $n)} }

# The rows of a pond of a seed, a style, and modifiers, or "" when this
# seed gives no good pond.
proc gen::pond {seed style mods} {
    seed $seed
    set W 12; set H 9
    set g {}
    for {set y 0} {$y < $H} {incr y} {
        set r {}
        for {set x 0} {$x < $W} {incr x} { lappend r [expr {$x == 0 || $y == 0 || $x == $W - 1 || $y == $H - 1 ? "#" : "."}] }
        lappend g $r
    }
    set free {}
    proc put {c} {
        upvar 1 g g W W H H
        for {set k 0} {$k < 200} {incr k} {
            set x [expr {1 + [pick [expr {$W - 2}]]}]; set y [expr {1 + [pick [expr {$H - 2}]]}]
            if {[lindex $g $y $x] eq "."} { lset g $y $x $c; return [list $x $y] }
        }
        return {}
    }
    set dens [dict get {open 0.07 rocks 0.06 water 0.06 maze 0.16} $style]
    set n [expr {int(70 * $dens + [pick 4])}]
    for {set k 0} {$k < $n} {incr k} { put "#" }
    for {set k 0} {$k < 1 + [pick 3]} {incr k} { put "=" }
    switch $style {
        rocks {
            # A wall of rocks across the pond, with the pick on one side.
            if {[rnd] < 0.5} {
                set y [expr {2 + [pick 5]}]
                for {set x 1} {$x < $W - 1} {incr x} { lset g $y $x R }
            } else {
                set x [expr {3 + [pick 6]}]
                for {set y 1} {$y < $H - 1} {incr y} { lset g $y $x R }
            }
            put K
        }
        water {
            # A band of water, with snow beside it: the skater stops on the
            # snow and faces the water.
            if {[rnd] < 0.5} {
                set y [expr {2 + [pick 5]}]
                for {set x 1} {$x < $W - 1} {incr x} { lset g $y $x o }
                for {set k 0} {$k < 2 + [pick 2]} {incr k} { lset g [expr {$y + ([rnd] < 0.5 ? -1 : 1)}] [expr {1 + [pick [expr {$W - 2}]]}] = }
            } else {
                set x [expr {3 + [pick 6]}]
                for {set y 1} {$y < $H - 1} {incr y} { lset g $y $x o }
                for {set k 0} {$k < 2 + [pick 2]} {incr k} { lset g [expr {1 + [pick [expr {$H - 2}]]}] [expr {$x + ([rnd] < 0.5 ? -1 : 1)}] = }
            }
            put P
            if {[rnd] < 0.3} { put P }
        }
    }
    if {"thin" in $mods} { for {set k 0} {$k < 4 + [pick 5]} {incr k} { put "-" } }
    for {set k 0} {$k < 1 + [pick 3]} {incr k} { put "*" }
    if {[put S] eq ""} { return "" }
    # The flag goes on the square that needs the most moves to reach, and
    # for the styles of the items, on a square that no way reaches
    # without the item.
    set rows [lmap r $g { join $r "" }]
    array set d [depths $rows 1]
    array set nouse {}
    if {$style in {rocks water}} { array set nouse [depths $rows 0] }
    set best {}; set most 0
    foreach c [lsort [array names d]] {
        lassign [split $c ,] x y
        if {[lindex $g $y $x] ne "." || [info exists nouse($c)]} continue
        if {$d($c) > $most || ($d($c) == $most && [rnd] < 0.5)} { set most $d($c); set best [list $x $y] }
    }
    if {$best eq ""} { return "" }
    lset g [lindex $best 1] [lindex $best 0] F
    lmap r $g { join $r "" }
}

# The solver: a search by breadth from the start over the moves of the
# game: the four pushes and A. A state is the square, the way the skater
# faces, the pond, the bag, the selected item, and the count of flakes.
# Gives the shortest list of moves to the flag, or "none".
proc gen::solve {rows mods {limit 15000}} {
    set grid [lmap r $rows { split $r "" }]
    set y 0
    foreach r $grid {
        set x [lsearch $r S]
        if {$x >= 0} { set sx $x; set sy $y; lset grid $y $x . }
        incr y
    }
    set flakes [regexp -all {\*} [join $rows ""]]
    set gate [expr {"flakes" in $mods}]
    set start [list $sx $sy 0 1 $grid {} 0 0]
    set seen([list $sx $sy 0 1 $grid {} 0 0]) 1
    set todo [list [list $start {}]]
    set count 0
    while {[llength $todo]} {
        set next {}
        foreach item $todo {
            lassign $item st path
            foreach mv {up down left right use} {
                set r [move $st $mv $flakes $gate]
                if {$r eq ""} continue
                lassign $r ns end
                if {$end eq "water"} continue
                set m [expr {$end eq "bump" ? "bump-$mv" : $mv}]
                if {$end eq "flag"} { return [concat $path $m] }
                if {[info exists seen($ns)]} continue
                set seen($ns) 1
                if {[incr count] > $limit} { return none }
                lappend next [list $ns [concat $path $m]]
            }
        }
        set todo $next
    }
    return none
}

# One move of the game on a state: {state end}, with end stop, water,
# flag, or "" for a move that changes nothing. This is the rule of
# `push`, `crossed`, and `use` of the game.
proc gen::move {st mv flakes gate} {
    lassign $st x y dx dy grid bag sel got
    if {$mv eq "use"} {
        if {![llength $bag]} { return "" }
        set item [lindex $bag $sel]
        set fx [expr {$x + $dx}]; set fy [expr {$y + $dy}]
        set c [lindex $grid $fy $fx]
        if {!(($item eq "P" && $c eq "o") || ($item eq "K" && $c eq "R"))} { return "" }
        lset grid $fy $fx .
        set bag [lreplace $bag $sel $sel]
        return [list [list $x $y $dx $dy $grid $bag 0 $got] stop]
    }
    lassign [dict get {up {0 -1} down {0 1} left {-1 0} right {1 0}} $mv] dx dy
    set end stop
    set px $x; set py $y
    set path {}
    while 1 {
        set nx [expr {$x + $dx}]; set ny [expr {$y + $dy}]
        set c [lindex $grid $ny $nx]
        if {$c in {# R}} break
        # Thin ice cracks behind the skater.
        if {[lindex $grid $y $x] eq "-"} { lset grid $y $x o }
        set x $nx; set y $ny
        lappend path "$x,$y"
        if {$c eq "*"} { lset grid $y $x .; incr got }
        if {$c in {P K}} { lset grid $y $x .; lappend bag $c; set sel [expr {[llength $bag] - 1}] }
        if {$c eq "o"} { set end water; break }
        if {$c eq "="} { set end snow; break }
        if {$c eq "F" && (!$gate || $got == $flakes)} { set end flag; break }
    }
    if {$x == $px && $y == $py} {
        # A bump turns the skater.
        if {[lindex $st 2] == $dx && [lindex $st 3] == $dy} { return "" }
        return [list [list $x $y $dx $dy $grid $bag $sel $got] bump]
    }
    list [list $x $y $dx $dy $grid $bag $sel $got] $end $path
}

# The fewest moves to reach or pass each square, by a search over the
# full states with no flag on the pond: {square depth ...}. With use 0,
# A is not a move.
proc gen::depths {rows {use 1} {limit 3000}} {
    set grid [lmap r $rows { split $r "" }]
    set y 0
    foreach r $grid {
        set x [lsearch $r S]
        if {$x >= 0} { set sx $x; set sy $y; lset grid $y $x . }
        set x [lsearch $r F]
        if {$x >= 0} { lset grid $y $x . }
        incr y
    }
    set start [list $sx $sy 0 1 $grid {} 0 0]
    set seen($start) 1
    set depth($sx,$sy) 0
    set todo [list $start]
    set d 0; set count 0
    while {[llength $todo] && $count < $limit} {
        incr d
        set next {}
        foreach st $todo {
            foreach mv [expr {$use ? {up down left right use} : {up down left right}}] {
                set r [move $st $mv 0 0]
                if {$r eq ""} continue
                lassign $r ns end path
                foreach c $path { if {![info exists depth($c)]} { set depth($c) $d } }
                if {$end eq "water" || [info exists seen($ns)]} continue
                set seen($ns) 1
                incr count
                lappend next $ns
            }
        }
        set todo $next
    }
    array get depth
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
# The list of ponds. `gens` has the ponds of the generator that ship with
# the game, from easy to hard: {name seed style mods par theme}. Par is
# the length of the way of the solver, and tests/toys.sh solves each
# pond again. tools/toys-curate.tcl made the list: it made many ponds,
# kept the ones with a way of a good length that uses the idea of its
# style, and put them in the order of their length.
# ---------------------------------------------------------------------
set modName {thin "Thin ice" flakes "Every flake" limit "Move limit"}
set gens {
    {{Lagoon Open Ice 1} 440 open {} 6 210009}
    {{Lagoon Open Ice 2} 642 open {} 6 210009}
    {{Lagoon Open Ice 3} 1349 open {} 6 210009}
    {{Moss Snowbanks 1} 426 maze {} 8 95002}
    {{Moss Snowbanks 2} 1032 maze {} 8 95002}
    {{Moss Snowbanks 3} 1436 maze {} 8 95002}
    {{Ember Rock Wall 1} 267 rocks {} 7 30001}
    {{Ember Rock Wall 2} 570 rocks {} 7 30001}
    {{Ember Rock Wall 3} 469 rocks {} 8 30001}
    {{Ember Rock Wall 4} 2893 rocks {} 8 30001}
    {{Iris Open Ice 1} 10176 open thin 7 260003}
    {{Iris Open Ice 2} 12196 open thin 7 260003}
    {{Iris Open Ice 3} 6843 open thin 8 260003}
    {{Jade Crossing 1} 912 water {} 9 170011}
    {{Jade Crossing 2} 1417 water {} 9 170011}
    {{Jade Crossing 3} 2225 water {} 9 170011}
    {{Jade Crossing 4} 3235 water {} 9 170011}
    {{Orchid Snowbanks 1} 5499 maze thin 9 330002}
    {{Orchid Snowbanks 2} 6004 maze thin 9 330002}
    {{Orchid Snowbanks 3} 9438 maze thin 10 330002}
    {{Pollen Rock Wall 1} 3216 rocks flakes 11 60003}
    {{Pollen Rock Wall 2} 4731 rocks flakes 11 60003}
    {{Pollen Rock Wall 3} 5741 rocks flakes 11 60003}
    {{Moss Open Ice 1} 2158 open flakes 9 120005}
    {{Moss Open Ice 2} 2562 open flakes 9 120005}
    {{Moss Open Ice 3} 3471 open flakes 10 120005}
    {{Glacier Crossing 1} 3285 water thin 10 230002}
    {{Violet Snowbanks 1} 3348 maze limit 10 300001}
    {{Violet Snowbanks 2} 2641 maze limit 11 300001}
    {{Violet Snowbanks 3} 3146 maze limit 11 300001}
    {{Ember Rock Wall 5} 2363 rocks limit 9 15007}
    {{Ember Rock Wall 6} 4080 rocks limit 10 15007}
    {{Ember Rock Wall 7} 4181 rocks limit 11 15007}
    {{Lagoon Crossing 1} 4558 water flakes 10 190004}
    {{Lagoon Crossing 2} 2437 water flakes 13 190004}
    {{Lagoon Crossing 3} 10719 water flakes 13 190004}
    {{Violet Snowbanks 4} 2712 maze {thin flakes} 10 280008}
    {{Violet Snowbanks 5} 4934 maze {thin flakes} 11 280008}
    {{Violet Snowbanks 6} 5338 maze {thin flakes} 13 280008}
    {{Mint Crossing 1} 3801 water limit 13 140010}
    {{Mint Crossing 2} 2185 water limit 14 140010}
    {{Mint Crossing 3} 2690 water limit 14 140010}
    {{Rose Rock Wall 1} 3092 rocks {thin limit} 10 350007}
    {{Rose Rock Wall 2} 3294 rocks {thin limit} 10 350007}
    {{Rose Rock Wall 3} 3597 rocks {thin limit} 10 350007}
}
proc count {} { expr {[llength $::levels] + [llength $::gens] + [llength $::extra]} }

# A pond of the list: {name par rows mods theme}. A pond of the
# generator is made the first time it is needed.
proc levelData {n} {
    global levels gens extra lvcache
    if {[info exists lvcache($n)]} { return $lvcache($n) }
    set h [llength $levels]
    if {$n < $h} {
        lassign [lindex $levels $n] name par rows
        set out [list $name $par $rows {} 0]
    } elseif {$n < $h + [llength $gens]} {
        lassign [lindex $gens [expr {$n - $h}]] name seed style mods par theme
        set out [list $name $par [gen::pond $seed $style $mods] $mods $theme]
    } else {
        set seed [lindex $extra [expr {$n - $h - [llength $gens]}]]
        lassign [gen::fresh $seed] style mods rows par
        set out [list "Pond $seed" $par $rows $mods $seed]
    }
    set lvcache($n) $out
    return $out
}
proc levelId {n} {
    set h [llength $::levels]
    if {$n < $h} { return $n }
    if {$n < $h + [llength $::gens]} { return "g[lindex $::gens [expr {$n - $h}] 1]" }
    return "r[lindex $::extra [expr {$n - $h - [llength $::gens]}]]"
}
# The style of a pond of the generator, as a line of the side panel.
proc levelIdea {n} {
    set h [llength $::levels]
    if {$n < $h} { return "Made by hand" }
    if {$n < $h + [llength $::gens]} { set style [lindex $::gens [expr {$n - $h}] 2] } else {
        set style [lindex [gen::fresh [lindex $::extra [expr {$n - $h - [llength $::gens]}]]] 0]
    }
    dict get {open "Open ice" rocks "A wall of rocks" water "Open water" maze "Snowbanks"} $style
}
# The short code of a pond: its number in the list, or its seed for a
# pond of New set.
proc levelCode {n} {
    set id [levelId $n]
    expr {[string index $id 0] eq "r" ? "SP-[string range $id 1 end]" : "SP-[expr {$n + 1}]"}
}
proc done {n} { info exists ::stars([levelId $n]) }
proc doneCount {} { set k 0; for {set n 0} {$n < [count]} {incr n} { if {[done $n]} { incr k } }; return $k }
# A pond opens when one of the three ponds before it is done, so a hard
# pond does not block the game.
proc isOpen {n} {
    if {$n < 3} { return 1 }
    for {set k [expr {$n - 3}]} {$k < $n} {incr k} { if {[done $k]} { return 1 } }
    return 0
}
proc openCount {} { set k 0; for {set n 0} {$n < [count]} {incr n} { if {[isOpen $n]} { incr k } }; return $k }
# The first open pond that is not done.
proc continueAt {} {
    for {set n 0} {$n < [count]} {incr n} { if {[isOpen $n] && ![done $n]} { return $n } }
    return 0
}

# New set: eight ponds from the next seeds. Each seed gives its own
# style and modifiers, and `gen::fresh` proves it.
proc newSet {} {
    global extra nextSeed g
    set first [count]
    for {set k 0} {$k < 8} {incr k} { lappend extra $nextSeed; incr nextSeed }
    save
    set g(sel) $first
    sfx start
    drawPicker
}
# A pond of a seed of New set: {style mods rows par}. A seed that gives
# no pond with a way of 5 moves or more tries the next number of its
# stream.
proc gen::fresh {seed} {
    variable fresh
    if {[info exists fresh($seed)]} { return $fresh($seed) }
    set style [lindex {open rocks water maze} [expr {$seed % 4}]]
    set mods [lindex {{} thin flakes {} limit {thin flakes}} [expr {($seed / 4) % 6}]]
    for {set k 0} {$k < 40} {incr k} {
        set rows [pond [expr {$seed * 64 + $k}] $style $mods]
        if {$rows eq ""} continue
        set sol [solve $rows $mods]
        if {$sol eq "none" || [moves $sol] < 5} continue
        if {$style in {rocks water} && "use" ni $sol} continue
        set fresh($seed) [list $style $mods $rows [moves $sol]]
        return $fresh($seed)
    }
    set fresh($seed) [list open {} [lindex $::levels 0 2] 2]
}
# The moves of a way that count: a bump into a wall turns the skater and
# is not a move.
proc gen::moves {sol} { llength [lsearch -all -inline -not $sol bump*] }

# ---------------------------------------------------------------------
# Themes. Theme 0 is the classic ice of the ponds made by hand. Each other
# theme comes from its seed: a hue, a time of day (day, dusk, or night),
# the colors of the ice, the snow, the water, the rocks, the skater, and
# the sky, and the weather (snow falls in some). `themeInk` checks the
# rules of contrast and makes a color darker until it passes: the water,
# the rock, the coat of the skater, the flag, and the snowflakes on the
# ice, and the text on the sky.
# ---------------------------------------------------------------------
array set classic {bg #0f1b2d panel #14233a text #eef5fb dim #8fa9c4 ice #d4ebf7 ice2 #c6e2f2 crack #a9cde4
    snow #f6fafd shadow #9dbad2 rock #6f7d90 rock2 #9aa8ba water #1b3a66 red #e5484d gold #ffc93c flake #3f8fd8
    thin #b9d6ea crackT #4d6f8c coat #24324a scarf #e5484d weather none}
proc themeInk {seed} {
    variable ::themeCache
    if {$seed == 0} { return [array get ::classic] }
    if {[info exists themeCache($seed)]} { return $themeCache($seed) }
    set r [expr {($seed * 48271) % 2147483647}]
    set rnd [list]
    for {set k 0} {$k < 6} {incr k} { set r [expr {($r * 48271) % 2147483647}]; lappend rnd [expr {$r / 2147483647.0}] }
    lassign $rnd a b c d e f
    set h [expr {$a * 360}]
    set tod [lindex {day dusk night} [expr {int($b * 3)}]]
    set L [dict get {day 0.88 dusk 0.8 night 0.7} $tod]
    set t [dict create \
        bg [hsl $h 0.4 [expr {$tod eq "day" ? 0.15 : 0.09}]] panel [hsl $h 0.35 0.17] text [hsl $h 0.3 0.95] dim [hsl $h 0.25 0.72] \
        ice [hsl $h 0.45 $L] ice2 [hsl $h 0.45 [expr {$L - 0.04}]] crack [hsl $h 0.4 [expr {$L - 0.14}]] \
        snow [hsl $h 0.3 [expr {min(0.97, $L + 0.1)}]] shadow [hsl $h 0.25 [expr {$L - 0.2}]] \
        rock [hsl [expr {$h + 180}] 0.1 0.42] rock2 [hsl [expr {$h + 180}] 0.1 0.6] water [hsl [expr {$h + 20}] 0.55 0.3] \
        red [hsl 355 0.75 0.5] gold #ffc93c flake [hsl [expr {$h + 200}] 0.65 0.45] \
        thin [hsl $h 0.35 [expr {$L - 0.07}]] crackT [hsl $h 0.4 [expr {$L - 0.4}]] \
        coat [hsl [expr {$c * 360}] 0.35 0.2] scarf [hsl [expr {$d * 360}] 0.75 0.5] \
        weather [expr {$e < 0.35 ? "snow" : "none"}] tod $tod hue $h]
    # The rules: {color on, ratio}. A color that fails gets 4 points darker.
    foreach {k on want} {water ice 3.0 rock ice 2.5 coat ice 4.5 red ice 3.0 flake ice 3.0 crackT thin 2.5 shadow snow 1.5 dim bg 4.5} {
        set l [dict get {water 0.3 rock 0.42 coat 0.2 red 0.5 flake 0.45 crackT 0.3 shadow 0.6 dim 0.72} $k]
        for {set i 0} {$i < 20 && [contrast [dict get $t $k] [dict get $t $on]] < $want} {incr i} {
            set l [expr {$k eq "dim" ? $l + 0.04 : $l - 0.04}]
            set hue [dict get {water 20 rock 180 coat 0 red 0 flake 200 crackT 0 shadow 0 dim 0} $k]
            set hh [expr {$k eq "coat" ? $c * 360 : $k eq "red" ? 355 : $h + $hue}]
            set sat [dict get {water 0.55 rock 0.1 coat 0.35 red 0.75 flake 0.65 crackT 0.4 shadow 0.25 dim 0.25} $k]
            dict set t $k [hsl $hh $sat [expr {min(0.98, $l)}]]
        }
    }
    set themeCache($seed) $t
}
proc themeName {seed} {
    if {$seed == 0} { return "Classic" }
    set t [themeInk $seed]
    set names {Ember Amber Pollen Moss Mint Jade Lagoon Glacier Iris Violet Orchid Rose}
    set n [lindex $names [expr {int([dict get $t hue] / 30) % 12}]]
    return "$n [string totitle [dict get $t tod]][expr {[dict get $t weather] eq "snow" ? ", snow" : ""}]"
}
# Puts the colors of a theme on the game.
proc useTheme {seed} {
    global ink
    array set ink [themeInk $seed]
    . configure -background $ink(bg)
    foreach w {.side .side.name .side.moves .side.stars .side.bagT .side.hint .side.act} { $w configure -background $ink(bg) }
    .c configure -background $ink(bg)
    .side.name configure -foreground $ink(text)
    foreach w {.side.moves .side.bagT .side.hint} { $w configure -foreground $ink(dim) }
}
# The weather of a theme: flakes of snow that fall over the pond.
proc weather {} {
    global ink
    .c delete wx
    if {$ink(weather) ne "snow"} return
    for {set k 0} {$k < 18} {incr k} {
        set x [expr {($k * 73) % 336}]; set y [expr {($k * 47) % 252}]
        .c create oval $x $y [expr {$x + 3}] [expr {$y + 3}] -width 0 -fill #ffffff -tags wx
    }
}
proc weatherTick {} {
    if {$::ink(weather) ne "snow" || $::g(frames) % 2} return
    foreach id [.c find withtag wx] {
        lassign [.c coords $id] x y
        if {$y > 252} { .c move $id [expr {fmod($x * 7 + 13, 336) - $x}] -258 } else { .c move $id [expr {sin(($y + $x) / 30.0) * 0.4}] 1 }
    }
}
# The rules of contrast of a theme, for the tests: 1 when each passes.
proc themeOk {seed} {
    set t [themeInk $seed]
    foreach {k on want} {water ice 3.0 rock ice 2.5 coat ice 4.5 red ice 3.0 flake ice 3.0 crackT thin 2.5 shadow snow 1.5 dim bg 4.5} {
        if {[contrast [dict get $t $k] [dict get $t $on]] < $want} { return 0 }
    }
    return 1
}

title
# The loop and the actions of ztk::game (docs/game-loop.md). The keys:
# the arrows or W, A, S, and D move, Space or Z is A, X is B, and Enter
# is Start. Each action of a step goes to toy_input, as the keys and the
# gamepad of the web page of the site do (docs/site/toys.js).
foreach {name keys} {left {Left a} right {Right d} up {Up w} down {Down s} a {space z} b x start {Return KP_Enter}} {
    ztk::game action $name -keys $keys
}
proc step {dt} {
    foreach name {left right up down a b start} {
        if {[ztk::game pressed $name]} { toy_input $name press }
        if {[ztk::game released $name]} { toy_input $name release }
    }
    tick
}
# The saved state of the last run. The web page of the site gives the
# state of localStorage to toy_restore after the start.
toy_restore [ztk::game load skatepond {}]
# On a touch screen the game fills the screen inside the insets, in
# either orientation.
if {$toy(touch)} { ztk::game view . -fit letterbox -orientation any }
# A hidden window, or an app in the background, pauses the loop. The
# game has no pause screen of its own, so it plays on at the return.
bind . <<GameResume>> { ztk::game resume }
ztk::game loop -update step -rate 60
