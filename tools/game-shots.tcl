# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Helpers for the pictures of the game tutorials (tools/pictures.py). The
# script of a game runs first, then this file, then the script of the
# picture. `frames N` runs N frames of the game at once. The timer of the
# game then does nothing, so each run gives the same picture.
rename tick ::shot_tick
proc tick {} {}
proc frames {n} { for {set i 0} {$i < $n} {incr i} { shot_tick } }
# Presses each key of a list (left, right, up, down, a, b, or start), and
# runs 40 frames after each press. A word bump-DIR of a solver is DIR.
proc keys {list} {
    foreach k $list {
        regsub {^bump-} $k {} k
        if {$k eq "use"} { set k a }
        toy_input $k press
        toy_input $k release
        frames 40
    }
}
# Lamplighter: runs n frames of a street of the generator, with a tap at
# each place where the generator proved one (run(taps)).
proc walk {n} {
    for {set i 0} {$i < $n} {incr i} {
        if {[llength $::run(taps)] && $::h(x) >= [lindex $::run(taps) 0]} {
            set ::run(press) 1
            set ::run(taps) [lrange $::run(taps) 1 end]
        }
        frames 1
    }
}
# Tin Moon: flies at most n frames of the plan of the bot of a sky.
proc flyPlan {plan n} {
    foreach part $plan {
        lassign $part target k
        for {set i 0} {$i < $k} {incr i} {
            if {[incr n -1] < 0 || $::g(state) ne "play"} return
            gen::steer $target
            frames 1
        }
    }
}
