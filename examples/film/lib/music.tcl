# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The music bed of the commercial: smooth synthwave at 120 BPM, Am F C G,
# with piano and drums, made by ztcl::audio. `musicBar N T` plays bar N
# at T ms from the start: live with -in, or with the offline device.
#
# The arrangement, by bar (2000 ms each): 0-1 the intro grows from a
# whisper of pad; 2-3 piano and bass; 4-5 the studio plays the beat, so
# the bed keeps only hats; 6-17 the full groove with the hook; 18 to
# 41 s the riser; the drop at 41 s; the last chord of A at 55.5 s rings.
array set ::tones {}
proc mfreq {m} { expr {440.0 * pow(2, ($m - 69) / 12.0)} }
# tn WAVE MIDI LEN GAIN ?ATTACK? ?DETUNE-CENTS?
set ::bed 1.0
proc tn {wave m len gain {atk 3} {cents 0}} {
    set gain [expr {round($gain * $::bed * 1000) / 1000.0}]
    if {$atk < 2} { set atk 2 }
    set k "$wave $m $len $gain $atk $cents"
    if {![info exists ::tones($k)]} {
        set f [expr {$wave eq "noise" ? 1000 : [mfreq $m] * pow(2, $cents / 1200.0)}]
        set ::tones($k) [ztcl::audio load -wave $wave -freq $f -length $len -attack $atk -decay [expr {max(1, $len - $atk - 2)}] -sustain 0 -gain $gain]
    }
    return $::tones($k)
}
set ::now0 0
# The offline device mixes at most a few hundred voices that wait, so a
# whole film of plays at once would steal the early notes. Offline, the
# plays wait here and go to the device half a second before they sound,
# as the live film queues them a few seconds ahead.
if {$::offline && [info commands ::ztcl::audio0] eq ""} {
    namespace eval ::ztcl {}
    rename ::ztcl::audio ::ztcl::audio0
    set ::pend {}
    proc ::ztcl::audio {sub args} {
        if {$sub eq "play" && [lindex $args 1] eq "-at" && [llength $args] == 3} {
            lappend ::pend [list [lindex $args 2] [lindex $args 0]]
            return
        }
        if {$sub ne "render"} { return [::ztcl::audio0 $sub {*}$args] }
        set ms [lindex $args 0]
        set opts [lrange $args 1 end]
        set pend [lsort -integer -index 0 $::pend]
        set ::pend {}
        set i 0
        set out ""
        for {set c 0} {$c < $ms} {incr c 500} {
            set end [expr {($c + 500) * 48}]
            while {$i < [llength $pend] && [lindex $pend $i 0] < $end} {
                lassign [lindex $pend $i] f s
                ::ztcl::audio0 play $s -at $f
                incr i
            }
            append out [::ztcl::audio0 render [expr {min(500, $ms - $c)}] {*}$opts]
        }
        return $out
    }
}
proc at {ms s} {
    if {$::offline} {
        ztcl::audio play $s -at [expr {int($ms * 48)}]
    } else {
        # The live engine has 64 voices and drops the earliest queued
        # one when full, so each note goes to it only 250 ms ahead.
        set in [expr {$ms - ([clock milliseconds] - $::now0)}]
        if {$in > 300} {
            after [expr {int($in - 250)}] [list at $ms $s]
            return
        }
        if {$in < 0} {set in 0}
        ztcl::audio play $s -in $in
    }
}
# A piano note: a soft quick attack, a long fade, a little square for
# the hammer and a quiet octave.
# With the recorded track, the track's own ending rings out instead.
proc piano {t m len g} {
    if {[file exists $::musicFile]} return
    at $t [tn sine $m $len $g 3]
    at $t [tn square $m [expr {$len/4}] [expr {$g*0.08}] 3]
    at $t [tn sine [expr {$m+12}] [expr {$len/2}] [expr {$g*0.22}] 3]
}
set ::prog {{57 60 64} {53 57 60} {48 52 55} {55 59 62}}
# Plays only the part of a bar in the window [lo, hi) ms of the bar.
set ::win {0 2000}
proc bt {t d s} {
    lassign $::win lo hi
    if {$d >= $lo && $d < $hi} { at [expr {$t + $d}] $s }
}
proc musicBar {n t} {
    # With the recorded track, bar 0 starts it and the bars are silent.
    if {[file exists $::musicFile]} {
        if {$n == 0} { musicStart }
        return
    }
    set ::bed 0.32
    if {$n == 20} {
        set ::win {0 800}; musicBar0 riser $n $t
        set ::win {1000 2000}; musicBar0 drop $n $t
    } elseif {$n >= 18 && $n < 20} {
        set ::win {0 2000}; musicBar0 riser $n $t
    } elseif {$n == 27} {
        set ::win {0 1500}; musicBar0 drop $n $t
        set ::win {0 2000}; endChord [expr {$t + 1500}]
    } elseif {$n < 27} {
        set ::win {0 2000}
        musicBar0 [expr {$n < 2 ? "intro" : $n < 4 ? "build" : $n < 6 ? "studio" : $n > 20 ? "drop" : "groove"}] $n $t
    }
    set ::win {0 2000}
    set ::bed 1.0
}
# The last chord: A minor resolved to A major's open fifth, with a long
# detuned pad and piano, ringing out under the end title.
proc endChord {t} {
    foreach m {45 57 64 69 72 76} g {0.16 0.07 0.06 0.06 0.04 0.035} {
        if {$m == 57} { foreach c {-6 6} { at $t [tn saw $m 4000 0.022 40 $c] } }
        at $t [tn sine $m 4000 $g 30]
    }
    foreach m {57 64 69 72} d {0 60 120 180} { piano [expr {$t + $d}] [expr {$m + 12}] 3000 0.12 }
    at $t [tn sine 33 2200 0.35 4]
    at $t [tn noise 0 1800 0.05 6]
}
proc musicBar0 {sec n t} {
    set chord [lindex $::prog [expr {$n % 4}]]
    set root [expr {[lindex $chord 0] - 24}]
    set drop [expr {$sec eq "drop"}]
    set riser [expr {$sec eq "riser"}]
    # Pads: two detuned saws and a sine per note. The intro swells from
    # near silence across its first two bars.
    # One set of pad tones serves every section, to keep the loaded
    # sound memory small: the intro starts on the sines alone.
    foreach m $chord {
        if {$sec ne "intro" || $n > 0} { foreach c {-8 8} { bt $t 0 [tn saw $m 1990 0.032 500 $c] } }
        bt $t 0 [tn sine [expr {$m + 12}] 1990 0.026 500 3]
    }
    if {$sec eq "intro"} {
        if {$n == 1} { foreach m $chord d {1000 1250 1500} { piano [expr {$t + $d}] [expr {$m + 12}] 1400 0.06 } }
        return
    }
    # Piano: the chord on 1, a stab on the and of 2, and 4, with an echo.
    if {!$riser || $n == 18} {
        foreach d {0 750 1500} g {0.12 0.07 0.08} {
            foreach m $chord {
                if {$d >= [lindex $::win 0] && $d < [lindex $::win 1]} {
                    piano [expr {$t + $d}] [expr {$m + 12}] [expr {$d ? 600 : 1400}] $g
                    bt $t [expr {$d + 375}] [tn sine [expr {$m + 12}] 400 0.02 4 6]
                }
            }
        }
    }
    # Bass: rolling eighths, root and octave, softly attacked.
    if {!$riser || $n == 18} {
        for {set e 0} {$e < 8} {incr e} {
            set m [expr {$root + ($e % 2 ? 12 : 0)}]
            set g [expr {$sec eq "build" ? 0.6 : 1.0}]
            bt $t [expr {$e*250}] [tn saw $m 230 [expr {0.08*$g}] 5 -4]
            bt $t [expr {$e*250}] [tn sine $m 230 [expr {0.20*$g}] 5]
        }
    }
    # Drums. Hats from the build; kick and snare once the studio is done.
    set full [expr {$sec in {groove drop} || ($riser && $n == 18)}]
    for {set b 0} {$b < 4} {incr b} {
        set d [expr {$b * 500}]
        if {$full} {
            bt $t $d [tn sine 31 240 0.8 3]; bt $t $d [tn sine 43 50 0.25 3]; bt $t $d [tn noise 0 10 0.05 2]
            if {$b % 2} { bt $t $d [tn noise 0 300 0.16 3]; bt $t $d [tn sine 52 120 0.22 3]; bt $t $d [tn sine 59 80 0.10 3] }
        }
        if {$sec ne "riser"} {
            foreach h {0 125 250 375} {
                set hg [expr {$h == 250 ? 0.05 : 0.022}]
                if {$sec eq "build"} { set hg [expr {$hg * ($n - 1) * 0.5}] }
                bt $t [expr {$d + $h}] [tn noise 0 [expr {$h == 250 ? 60 : 25}] $hg 2]
            }
        }
    }
    if {$full && $n % 4 == 3} { foreach k {1625 1750 1875} { bt $t $k [tn noise 0 90 0.09 3]; bt $t $k [tn sine [expr {50 - ($k-1500)/60}] 90 0.15 3] } }
    # The arpeggio: soft detuned sines with a quiet echo.
    if {$sec ne "build"} {
        set notes [concat $chord [lmap m $chord {expr {$m + 12}}]]
        set ag [expr {$riser ? 0.03 + ($n - 18) * 0.012 : 0.04}]
        for {set s 0} {$s < 16} {incr s} {
            set m [expr {[lindex $notes [expr {($s * 2 + ($s / 4)) % [llength $notes]}]] + 12}]
            bt $t [expr {$s * 125}] [tn sine $m 140 $ag 4 -5]
            bt $t [expr {$s * 125 + 375}] [tn sine $m 140 [expr {$ag*0.35}] 4 5]
        }
    }
    # The hook, an octave up after the drop.
    if {$sec in {groove drop}} {
        set up [expr {$drop ? 12 : 0}]
        set sh [lindex {0 -3 -8 -1} [expr {$n % 4}]]
        foreach h {{0 76 450} {500 74 200} {750 72 700} {1500 71 200} {1750 72 220}} {
            lassign $h d m l
            set m [expr {$m + $sh + $up}]
            set hg [expr {$drop ? 0.75 : 1.0}]
            bt $t $d [tn saw $m $l [expr {0.025*$hg}] 25 -7]
            bt $t $d [tn saw $m $l [expr {0.025*$hg}] 25 7]
            bt $t $d [tn sine $m $l [expr {0.065*$hg}] 25]
            bt $t [expr {$d + 375}] [tn sine $m $l [expr {0.02*$hg}] 25 4]
        }
    }
    # The riser: a climbing saw line, a swelling noise and a snare roll
    # that tightens into the drop at 41 s.
    if {$riser} {
        set k [expr {($n - 18) * 2000}]
        for {set s 0} {$s < 16} {incr s} {
            set p [expr {int(($k + $s * 125) / 625) / 8.0}]
            set m [expr {57 + int($p * 24)}]
            foreach c {-10 10} { bt $t [expr {$s*125}] [tn saw $m 160 [expr {0.008 + $p*0.03}] 20 $c] }
            bt $t [expr {$s*125}] [tn noise 0 140 [expr {0.01 + $p*0.09}] 60]
            set step [expr {$p < 0.4 ? 4 : $p < 0.8 ? 2 : 1}]
            if {$s % $step == 0} { bt $t [expr {$s*125}] [tn noise 0 70 [expr {0.04 + $p*0.12}] 3]; bt $t [expr {$s*125}] [tn sine 52 70 [expr {0.06 + $p*0.12}] 3] }
            if {$s % 4 == 0 && $p < 0.8} { bt $t [expr {$s*125}] [tn sine 31 200 [expr {0.5 - $p*0.3}] 3] }
        }
    }
    # The drop: a sub boom and a long soft crash; crashes every 8 bars.
    if {$sec eq "drop" && $n == 20} {
        bt $t 1000 [tn sine 28 1400 0.45 4]; bt $t 1000 [tn noise 0 2200 0.12 4]
        foreach m $chord { foreach c {-8 8} { bt $t 1000 [tn saw $m 1000 0.036 20 $c] } }
    } elseif {$sec in {groove drop} && $n % 8 == 0} { bt $t 0 [tn noise 0 1600 0.06 4] }
}
proc whoosh {t} {
    at $t [tn noise 0 420 0.05 200]
    at $t [tn sine 88 300 0.03 120 -6]
    at $t [tn sine 88 300 0.03 120 6]
}
proc sparkle {t} {
    foreach {d m} {0 88 70 93 140 100} { piano [expr {$t + $d}] $m 400 0.05 }
}
# Starts the music at film time 0: the file sound/music.wav when it is
# there, else the synthesized bars. The file peaks at -1.5 dBFS; the
# gain sets it about 6-8 dB under the app sounds of the busy scenes.
set ::musicGain 0.5
proc musicStart {} {
    if {[file exists $::musicFile]} {
        set ::bed $::musicGain
        at 0 [ztcl::audio load $::musicFile -gain $::bed]
        set ::bed 1.0
    } else {
        for {set n 0} {$n < 30} {incr n} { musicBar $n [expr {$n * 2000}] }
    }
}
set ::musicFile [file join [file dirname [file dirname [file normalize [info script]]]] sound music.wav]
