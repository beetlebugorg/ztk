# Makes the list of the shipped levels of a game of docs/toys/ from its
# generator: many candidates, each proved by the solver of the game, and
# the best of each idea kept, from easy to hard. It prints the list in
# the form of the game script and an estimate of the time of play.
#
#   ztk --headless tools/toys-curate.tcl GAME [FILE]
#
# GAME is skatepond, lamplighter, or tinmoon, and FILE another copy of the
# script of the game. A build with -Doptimize=ReleaseFast needs minutes
# for Skate Pond and Lamplighter, and about two hours for Tin Moon on a
# loaded host. The Debug build is much slower. The script prints the
# list to put in the game (gens, streets, or skies), the count of each
# idea, the levels that it dropped, and the estimate.
#
# The estimate of a level is the time to read it, a time for each move
# of the way of the solver at the pace of a person, and more tries on a
# hard level. The numbers of each game are in `pace` and in its curate
# proc. It is an estimate: no person played the levels to measure it.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set game [lindex $argv 0]
set here [file dirname [info script]]
# A second argument gives another file of the game.
source [expr {[llength $argv] > 1 ? [lindex $argv 1] : [file join $here .. docs toys $game.tcl]}]
foreach id [after info] { after cancel $id }

proc curate_skatepond {} {
    # Each idea: {style mods least most count theme}.
    set ideas {
        {open {} 4 6 3 210} {maze {} 5 8 3 95} {rocks {} 6 9 4 30} {open thin 5 8 3 260}
        {water {} 6 10 4 170} {maze thin 6 10 3 330} {rocks flakes 7 11 3 60} {open flakes 6 10 3 120}
        {water thin 7 11 3 230} {maze limit 7 11 3 300} {rocks limit 8 12 3 15} {water flakes 8 13 3 190}
        {maze {thin flakes} 8 13 3 280} {water limit 9 14 3 140} {rocks {thin limit} 9 14 3 350}
    }
    set words {open "Open Ice" maze "Snowbanks" rocks "Rock Wall" water "Crossing"}
    set out {}; set total 0.0; set seen {}
    foreach idea $ideas {
        lassign $idea style mods least most want hue
        set found {}
        for {set seed 1} {$seed < 160 && [llength $found] < 3 * $want} {incr seed} {
            set s [expr {$seed * 101 + [string length $style] * 7 + [llength $mods] * 1000 + $hue}]
            set rows [gen::pond $s $style $mods]
            if {$rows eq "" || $rows in $seen} continue
            set sol [gen::solve $rows $mods]
            if {$sol eq "none"} continue
            set n [gen::moves $sol]
            if {$n < $least || $n > $most} continue
            if {$style in {rocks water} && "use" ni $sol} continue
            # A modifier must change the way: the way with no modifier
            # is shorter, or ends in the water.
            if {[llength $mods]} {
                set plain [gen::solve [string map {- .} $rows] {}]
                if {"limit" ni $mods && $plain ne "none" && [gen::moves $plain] >= $n} continue
            }
            lappend found [list $n $s $rows]
        }
        # The longest ways of the idea, in the order of their length.
        set keep [lsort -integer -index 0 [lrange [lsort -integer -decreasing -index 0 $found] 0 [expr {$want - 1}]]]
        set k 0
        foreach f $keep {
            lassign $f n s rows
            lappend seen $rows
            incr k
            set theme [themeFor $hue [llength $out]]
            set name [uniqueName "[lindex [split [themeName $theme] " ,"] 0] [dict get $words $style]"]
            lappend out [list $name $s $style $mods $n $theme]
            set total [expr {$total + [pace $n [llength $mods]]}]
        }
        puts stderr "idea $style $mods: [llength $found] candidates, kept [llength $keep]"
    }
    report $out $total
}
# The pace of Skate Pond: 20 s to read a pond, 5 s for each move, and
# 10 % more tries for each move past 5 and for each modifier.
proc pace {n m} { expr {(20 + 5.0 * $n) * (1 + 0.1 * max(0, $n - 5) + 0.1 * $m)} }
# A theme seed near a hue, so a group of levels shares its colors.
proc themeFor {hue k} {
    for {set s [expr {$hue * 1000 + 1}]} {$s < $hue * 1000 + 5000} {incr s} {
        set t [themeInk $s]
        if {(abs([dict get $t hue] - $hue) < 15 || abs([dict get $t hue] - $hue) > 345) && [themeOk $s]} { return $s }
    }
    error "no theme near the hue $hue"
}

proc curate_lamplighter {} {
    # Each idea: {style mods length diff count hue}.
    set ideas {
        {mixed {} 10 0.0 2 250} {roofs {} 14 0.05 2 20} {canal {} 16 0.05 3 190} {orchard {} 18 0.1 3 100}
        {mixed every 18 0.1 3 280} {roofs short 20 0.15 3 40} {canal every 22 0.2 3 210} {orchard fast 24 0.2 3 120}
        {mixed {every short} 26 0.25 3 300} {roofs fast 28 0.3 3 0} {canal {short fast} 30 0.35 3 170}
        {orchard {every fast} 32 0.4 3 80} {roofs {every short} 34 0.45 3 330} {mixed {every short fast} 36 0.5 2 230}
        {canal {every short fast} 40 0.55 2 150}
    }
    set names {mixed "Lanes" roofs "Roofs" canal "Canal" orchard "Orchard"}
    set out {}; set total 0.0
    foreach idea $ideas {
        lassign $idea style mods len diff want hue
        set found {}
        for {set seed 1} {$seed < 60 && [llength $found] < $want} {incr seed} {
            set sd [expr {$seed * 977 + $len * 31 + $hue}]
            set theme [themeFor $hue [llength $out]]
            set st [list "" $sd $len $style $mods $theme $diff]
            runStart $st
            set ::g(level) 5
            set f 0
            while {$::g(state) eq "run" && $f < 20000} {
                if {[llength $::run(taps)] && $::h(x) >= [lindex $::run(taps) 0] - 1} { set ::run(press) 1; set ::run(taps) [lrange $::run(taps) 1 end] }
                runStep; incr f
            }
            if {$::g(state) ne "streetclear" || $::g(dark) > 0.8} { incr ::dropped; continue }
            lappend found [list $sd $theme $f]
        }
        set k 0
        foreach fd $found {
            lassign $fd sd theme f
            incr k
            set name [uniqueName "[lindex [split [themeName $theme] ,] 0] [dict get $names $style]"]
            lappend out [list $name $sd $len $style $mods $theme $diff]
            set total [expr {$total + (10 + $f / 60.0) * (1.5 + 0.3 * [llength $mods] + $diff)}]
        }
        puts stderr "idea $style $mods: kept [llength $found]"
    }
    puts "set streets {"
    foreach l $out { puts "    [list $l]" }
    puts "}"
    puts stderr "dropped $::dropped"
    puts stderr "streets [llength $out], estimate [format %.0f [expr {$total / 60}]] minutes"
}

proc curate_tinmoon {} {
    # Each idea: {style mods count hue}.
    set ideas {
        {plains {} 3 220} {hills {} 3 30} {spires {} 3 260} {plains lowfuel 2 180}
        {canyon {} 3 300} {hills gusts 3 120} {spires heavy 2 0} {plains motes 2 60}
        {canyon gusts 2 200} {hills {lowfuel heavy} 2 330} {spires gusts 2 90} {canyon motes 2 150}
        {hills {gusts motes} 2 270} {spires {heavy lowfuel} 2 40}
        {hills lowfuel 2 245} {spires motes 2 315} {canyon heavy 2 75} {plains gusts 2 135}
        {hills heavy 2 345} {canyon lowfuel 2 105} {spires lowfuel 2 285} {plains {gusts heavy} 2 15}
        {canyon {gusts lowfuel} 2 165} {hills {motes lowfuel} 2 205} {spires {gusts motes} 2 55}
    }
    set names {plains "Plains" hills "Hills" spires "Spires" canyon "Canyon"}
    set out {}; set total 0.0
    foreach idea $ideas {
        lassign $idea style mods want hue
        set found {}
        for {set seed 1} {$seed < 14 && [llength $found] < $want} {incr seed} {
            set sd [expr {$seed * 613 + $hue}]
            set ::cur [gen::sky $sd $style $mods]; set ::mods $mods
            set plan [gen::search 30]
            if {$plan eq "none"} { incr ::dropped; puts stderr "  seed $sd: no plan"; continue }
            lassign [gen::flyPlan $plan] r f
            if {$r ne "pad"} continue
            if {"motes" in $mods && $::g(motes) < [llength [level motes]]} continue
            lappend found [list $sd $plan $f]
        }
        set k 0
        foreach fd $found {
            lassign $fd sd plan f
            incr k
            set theme [themeFor $hue [llength $out]]
            set name [uniqueName "[lindex [split [themeName $theme] " ,"] 0] [dict get $names $style]"]
            lappend out [list $name $sd $style $mods $theme $plan]
            set total [expr {$total + (15 + $f * 1.3 / 60.0) * (1.5 + 0.3 * [llength $mods])}]
        }
        puts stderr "idea $style $mods: kept [llength $found]"
    }
    # From easy to hard: by the count of modifiers.
    set out [lsort -stable -command {apply {{a b} { expr {[llength [lindex $a 3]] - [llength [lindex $b 3]]}}}} $out]
    puts "set skies {"
    foreach l $out { puts "    [list $l]" }
    puts "}"
    puts stderr "dropped $::dropped"
    puts stderr "skies [llength $out], estimate [format %.0f [expr {$total / 60}]] minutes"
}

# A name with the next number of its words: "Moss Hills 1", "Moss Hills 2".
proc uniqueName {words} { dict incr ::names $words; return "$words [dict get $::names $words]" }
set names {}
set dropped 0
proc report {out total} {
    puts "set gens {"
    foreach l $out { puts "    [list $l]" }
    puts "}"
    puts stderr "levels [llength $out], estimate [format %.0f [expr {$total / 60}]] minutes"
}
curate_$game
exit
