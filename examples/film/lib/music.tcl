# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-3-Clause
# The music bed of the commercial: smooth synthwave at 120 BPM, Am F C G,
# with piano and drums, made by ztcl::audio. `musicBar N T` plays bar N
# at T ms from the start: live with -in, or with the offline device.
array set ::tones {}
proc mfreq {m} { expr {440.0 * pow(2, ($m - 69) / 12.0)} }
# tn WAVE MIDI LEN GAIN ?ATTACK? ?DETUNE-CENTS?
proc tn {wave m len gain {atk 3} {cents 0}} {
    set k "$wave $m $len $gain $atk $cents"
    if {![info exists ::tones($k)]} {
        set f [expr {$wave eq "noise" ? 1000 : [mfreq $m] * pow(2, $cents / 1200.0)}]
        set ::tones($k) [ztcl::audio load -wave $wave -freq $f -length $len -attack $atk -decay [expr {max(1, $len - $atk - 2)}] -sustain 0 -gain $gain]
    }
    return $::tones($k)
}
set ::now0 0
proc at {ms s} {
    if {$::offline} {
        ztcl::audio play $s -at [expr {int($ms * 48)}]
    } else {
        set in [expr {$ms - ([clock milliseconds] - $::now0)}]
        if {$in < 0} {set in 0}
        ztcl::audio play $s -in $in
    }
}
# A piano note: a bright quick attack, a long fade, and a soft octave.
proc piano {t m len g} {
    at $t [tn sine $m $len $g 2]
    at $t [tn square $m [expr {$len/3}] [expr {$g*0.18}] 2]
    at $t [tn sine [expr {$m+12}] [expr {$len/2}] [expr {$g*0.3}] 2]
}
set ::prog {{57 60 64} {53 57 60} {48 52 55} {55 59 62}}
proc musicBar {n t} {
    set chord [lindex $::prog [expr {$n % 4}]]
    set root [expr {[lindex $chord 0] - 24}]
    set intro [expr {$n < 1}]
    set riser [expr {$n == 24 || $n == 25}]
    set drop [expr {$n >= 26}]
    # Pads: two detuned saws per note, a slow swell.
    foreach m $chord {
        foreach c {-9 9} { at $t [tn saw $m 1980 0.035 600 $c] }
    }
    # Piano: the chord on 1, a syncopated stab on the and of 2, and 4.
    foreach d {0 750 1500} g {0.14 0.09 0.10} {
        foreach m $chord { piano [expr {$t + $d}] [expr {$m + 12}] [expr {$d ? 600 : 1400}] $g }
    }
    if {$intro} { return }
    # Bass: rolling eighths, root and octave.
    if {!$riser} {
        for {set e 0} {$e < 8} {incr e} {
            set m [expr {$root + ($e % 2 ? 12 : 0)}]
            at [expr {$t + $e*250}] [tn saw $m 230 0.10 8]
            at [expr {$t + $e*250}] [tn sine $m 230 0.20 8]
        }
    }
    # Drums: a punchy kick, a snare with body on 2 and 4, sixteenth hats.
    for {set b 0} {$b < 4} {incr b} {
        set bt [expr {$t + $b * 500}]
        if {!$riser || $b == 0} { at $bt [tn sine 31 240 0.9 1]; at $bt [tn sine 45 40 0.4 1]; at $bt [tn noise 0 12 0.15 1] }
        if {$b % 2 && !$riser} { at $bt [tn noise 0 380 0.22 2]; at $bt [tn sine 52 120 0.30 1]; at $bt [tn sine 59 80 0.15 1] }
        if {$b == 3 && $n % 4 == 3 && !$riser} { foreach k {125 250 375} { at [expr {$bt + $k}] [tn noise 0 90 0.12 1]; at [expr {$bt + $k}] [tn sine [expr {50 - $k/60}] 90 0.2 1] } }
        foreach h {0 125 250 375} { at [expr {$bt + $h}] [tn noise 0 [expr {$h == 250 ? 70 : 30}] [expr {$h == 250 ? 0.06 : 0.03}] 1] }
    }
    # The arpeggio: soft sines with an echo.
    set notes [concat $chord [lmap m $chord {expr {$m + 12}}]]
    for {set s 0} {$s < 16} {incr s} {
        set m [expr {[lindex $notes [expr {($s * 2 + ($s / 4)) % [llength $notes]}]] + 12}]
        at [expr {$t + $s * 125}] [tn sine $m 140 0.05 4]
        at [expr {$t + $s * 125 + 375}] [tn sine $m 140 0.02 4]
    }
    # The hook, from bar 4, an octave up in the drop.
    if {$n >= 4 && !$riser} {
        set up [expr {$drop ? 12 : 0}]
        set sh [lindex {0 -3 -8 -1} [expr {$n % 4}]]
        foreach h {{0 76 450} {500 74 200} {750 72 700} {1500 71 200} {1750 72 220}} {
            lassign $h d m l
            set m [expr {$m + $sh + $up}]
            at [expr {$t + $d}] [tn saw $m $l 0.045 30 -6]
            at [expr {$t + $d}] [tn sine $m $l 0.07 30]
            at [expr {$t + $d + 375}] [tn sine $m $l 0.025 30]
        }
    }
    if {$riser} {
        for {set s 0} {$s < 16} {incr s} { at [expr {$t + $s*125}] [tn noise 0 120 [expr {0.02 + ($n-24)*0.05 + $s*0.004}] 20] }
        for {set s 0} {$s < 16} {incr s [expr {$n == 25 ? 1 : 2}]} { at [expr {$t + $s*125}] [tn noise 0 80 [expr {0.08 + $s*0.01}] 1]; at [expr {$t + $s*125}] [tn sine 50 80 0.2 1] }
    }
    if {$n == 26 || ($n % 8 == 0 && $n > 0)} { at $t [tn noise 0 1600 [expr {$n == 26 ? 0.14 : 0.07}] 2] }
}
proc whoosh {t} {
    at $t [tn noise 0 420 0.07 200]
    at $t [tn sine 88 300 0.05 120]
}
proc sparkle {t} {
    foreach {d m} {0 88 70 93 140 100} { piano [expr {$t + $d}] $m 400 0.06 }
}
