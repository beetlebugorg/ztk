# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 1. Listen: a DJ app with two decks. A concept mock-up: it
# looks like an app and only plays a demo. Everything that moves in
# time with the music is computed each frame from the beat helpers of
# main.tcl, so the picture stays locked to the sound.

# Milliseconds since the last onset of KIND (kicks or snares) at film
# time NOW. Without sound/beat.tcl, kicks fall on each beat and snares
# on beats 2 and 4.
proc beatSince {kind now} {
    if {[info exists ::beat($kind)] && [llength $::beat($kind)]} {
        set i [lsearch -bisect -real $::beat($kind) $now]
        if {$i < 0} { return 1e9 }
        return [expr {$now - [lindex $::beat($kind) $i]}]
    }
    set p [expr {($now - $::beat(t0)) / $::beat(beatms)}]
    if {$p < 0} { return 1e9 }
    if {$kind eq "kicks"} { return [expr {($p - floor($p)) * $::beat(beatms)}] }
    set q [expr {$p - 1}]
    if {$q < 0} { return 1e9 }
    return [expr {fmod($q, 2.0) * $::beat(beatms)}]
}
# A flash from 1 at the onset down to 0 over DUR ms.
proc beatFlash {kind now {dur 180.0}} { expr {max(0.0, 1.0 - [beatSince $kind $now] / $dur)} }
# Loudness and bands, with a beat-shaped pulse when there is no analysis.
proc djEnv {p} {
    if {[info exists ::beat(env)]} { return [beatEnv] }
    if {$p < 0} { return 0.1 }
    expr {0.3 + 0.6 * exp(-4.0 * ($p - floor($p)))}
}
proc djBands {p} {
    if {[info exists ::beat(bands)]} { return [beatBands] }
    set f [expr {$p < 0 ? 1.0 : $p - floor($p)}]
    set out {}
    for {set k 0} {$k < 16} {incr k} {
        lappend out [expr {(0.75 - 0.03 * $k) * (0.35 + 0.65 * exp(-(3.0 + $k * 0.4) * $f)) + 0.08 * sin($k * 2.3 + floor($p) * 1.7)}]
    }
    return $out
}

# A knob: ring, value arc, cap, pointer.
proc dj_knob {c x y r val col label {tag ""}} {
    $c create oval [expr {$x-$r-4}] [expr {$y-$r-4}] [expr {$x+$r+4}] [expr {$y+$r+4}] -fill #08090c -outline "#1c1f27"
    $c create arc [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] -start -45 -extent 270 -style arc -outline #2a2e39 -width 3
    $c create arc [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] -start 90 -extent [expr {(0.5 - $val) * 270.0}] -style arc -outline $col -width 3 -tags ${tag}arc
    set ri [expr {$r - 5}]
    $c create oval [expr {$x-$ri}] [expr {$y-$ri}] [expr {$x+$ri}] [expr {$y+$ri}] -fill #2b2f3a -outline #3d4250
    $c create oval [expr {$x-$ri+3}] [expr {$y-$ri+3}] [expr {$x+$ri-3}] [expr {$y+$ri-3}] -fill #22252e -outline ""
    $c create line 0 0 0 0 -fill #ffffff -width 2 -capstyle round -tags ${tag}ptr
    dj_setknob $c $tag $x $y $r $val
    if {$label ne ""} { $c create text $x [expr {$y+$r+11}] -text $label -fill #6f7689 -font {Helvetica 7 bold} }
}
proc dj_setknob {c tag x y r val} {
    $c itemconfigure ${tag}arc -extent [expr {(0.5 - $val) * 270.0}]
    set a [expr {(225.0 - 270.0 * $val) * 3.14159265 / 180.0}]
    set ri [expr {$r - 6}]
    $c coords ${tag}ptr [expr {$x + 3 * cos($a)}] [expr {$y - 3 * sin($a)}] [expr {$x + $ri * cos($a)}] [expr {$y - $ri * sin($a)}]
}
# The waveform of a track at beat B (deterministic): a kick on each
# beat, a snare body on 2 and 4, and a busy top.
proc dj_wave {b seed} {
    set f [expr {$b - floor($b)}]
    set beat [expr {int(floor($b)) % 4}]
    set kick [expr {exp(-7.0 * $f)}]
    set sn [expr {($beat % 2 == 1) ? exp(-5.0 * abs($f - 0.02)) * 0.7 : 0.0}]
    set hat [expr {0.25 * exp(-9.0 * abs($f - 0.5))}]
    set n [expr {0.5 + 0.5 * sin($b * 37.1 + $seed) * cos($b * 11.3 - $seed)}]
    set bar [expr {int(floor($b / 16.0))}]
    set phrase [expr {0.75 + 0.25 * sin($bar * 1.9 + $seed)}]
    list [expr {min(1.0, (0.18 + 0.72 * $kick + 0.3 * $n * 0.6) * $phrase)}] [expr {min(1.0, 0.15 + $sn + $hat + 0.25 * $n)}]
}

set ::dj_ppb 72.0

proc sceneMusic {} {
    set c [stage #07080a]
    set p0 [beatPos]
    set ::dj_p0 $p0
    set ::dj_start [el]
    set bpm [format %.2f $::beat(bpm)]
    set cA #19c8ff; set cB #ff8a1f
    # Top bar.
    vgrad $c 0 0 1280 44 #191b21 #101115 4
    $c create line 0 44 1280 44 -fill #000000
    $c create polygon 20 30 30 12 40 30 34 30 30 22 26 30 -fill $cA -outline ""
    $c create polygon 30 34 40 16 50 34 -fill "" -outline $cB -width 2
    $c create text 60 22 -anchor w -text "AXIOM" -fill #f4f5f8 -font {Helvetica 15 bold}
    $c create text 140 22 -anchor w -text "DECKS PRO" -fill #6f7689 -font {Helvetica 9 bold}
    foreach {x t on} {240 "PERFORMANCE" 1 354 "ESSENTIALS" 0 454 "STEMS" 0} {
        set w [expr {[font measure {Helvetica 8 bold} $t] + 18}]
        rrect $c $x 12 [expr {$x+$w}] 32 4 -fill [expr {$on ? "#2a2e39" : "#15171d"}] -outline ""
        $c create text [expr {$x+$w/2}] 22 -text $t -fill [expr {$on ? "#ffffff" : "#6f7689"}] -font {Helvetica 8 bold}
    }
    rrect $c 560 8 720 36 6 -fill #0b0c0f -outline #23262f
    $c create text 576 22 -anchor w -text "MASTER" -fill #6f7689 -font {Helvetica 7 bold}
    $c create text 706 22 -anchor e -text "$bpm" -fill #ffffff -font {Courier 15 bold}
    rrect $c 728 8 816 36 6 -fill #3a0d14 -outline #ff3b55
    $c create oval 740 16 752 28 -fill #ff3b55 -outline "" -tags recdot
    $c create text 760 22 -anchor w -text "REC" -fill #ff8b9b -font {Helvetica 9 bold}
    $c create text 900 22 -anchor w -text "CPU" -fill #6f7689 -font {Helvetica 7 bold}
    rrect $c 924 17 990 27 3 -fill #0b0c0f -outline ""
    $c create rectangle 926 19 950 25 -fill #3ee08f -outline "" -tags cpu
    $c create text 1010 22 -anchor w -text "00:00:00" -fill #a6acbb -font {Courier 11 bold} -tags clock
    $c create text 1260 22 -anchor e -text "48 kHz  •  ASIO" -fill #6f7689 -font {Helvetica 8 bold}

    # Waveform strips, drawn once over 40 beats and moved each frame.
    set ppb $::dj_ppb
    set b0 [expr {floor($p0) - 10}]
    foreach d {A B} y {52 128} col [list $cA $cB] seed {1.3 4.1} {
        set cy [expr {$y + 34}]
        $c create rectangle 0 $y 1280 [expr {$y+68}] -fill #0b0c10 -outline ""
        $c create line 0 $cy 1280 $cy -fill #191c24
        for {set k 0} {$k < 40 * 24} {incr k} {
            set b [expr {$b0 + $k / 24.0}]
            set x [expr {640 + ($b - $p0) * $ppb}]
            lassign [dj_wave $b $seed] lo hi
            set h1 [expr {30 * $lo}]; set h2 [expr {30 * $hi * 0.8}]
            $c create line $x [expr {$cy-$h2}] $x [expr {$cy+$h2}] -fill [mix #0b0c10 #ffffff 0.55] -width 2 -tags wf$d
            $c create line $x [expr {$cy-$h1}] $x [expr {$cy+$h1}] -fill $col -width 2 -tags wf$d
        }
        for {set k 0} {$k <= 40} {incr k} {
            set b [expr {$b0 + $k}]
            set x [expr {640 + ($b - $p0) * $ppb}]
            set down [expr {int($b) % 4 == 0}]
            $c create line $x $y $x [expr {$y+68}] -fill [expr {$down ? "#ff3b55" : "#8a90a8"}] -width [expr {$down ? 2 : 1}] -tags wf$d
            if {$down} { $c create polygon [expr {$x-4}] $y [expr {$x+4}] $y $x [expr {$y+6}] -fill #ff3b55 -outline "" -tags wf$d }
        }
        # The played half dims.
        $c create rectangle 0 $y 640 [expr {$y+68}] -fill #000000 -stipple gray50 -outline ""
        $c create text 12 [expr {$y+10}] -anchor w -text $d -fill $col -font {Helvetica 10 bold}
    }
    set ::dj_off [expr {$p0}]
    # The playhead.
    $c create rectangle 638 52 642 196 -fill #ffffff -outline ""
    $c create polygon 632 52 648 52 640 60 -fill #ffffff -outline ""
    $c create polygon 632 196 648 196 640 188 -fill #ffffff -outline ""
    $c create line 0 196 1280 196 -fill #000000 -width 2

    # Decks.
    set ::dj_decks {}
    foreach d {A B} x0 {12 864} col [list $cA $cB] title {"Neon Skyline (Ext. Mix)" "Afterglow Circuit"} artist {"Lumen & Vale" "The Widgets"} key {"8A  Am" "8A  Am"} len {412 367} {
        set x1 [expr {$x0 + 404}]
        shadow $c $x0 204 $x1 712 10 #07080a 8
        rrect $c $x0 204 $x1 712 10 -fill #121419 -outline "#1f222b"
        # Header.
        rrect $c [expr {$x0+10}] 214 [expr {$x0+62}] 266 6 -fill [mix #121419 $col 0.35] -outline ""
        $c create text [expr {$x0+36}] 240 -text $d -fill #ffffff -font {Helvetica 26 bold}
        $c create text [expr {$x0+74}] 226 -anchor w -text $title -fill #f4f5f8 -font {Helvetica 12 bold}
        $c create text [expr {$x0+74}] 246 -anchor w -text $artist -fill #8b91a5 -font {Helvetica 10}
        $c create text [expr {$x0+74}] 262 -anchor w -text "-0:00.0" -fill $col -font {Courier 10 bold} -tags time$d
        rrect $c [expr {$x0+300}] 214 [expr {$x0+394}] 266 6 -fill #0b0c0f -outline "#23262f"
        $c create text [expr {$x0+386}] 232 -anchor e -text $bpm -fill #ffffff -font {Courier 16 bold}
        $c create text [expr {$x0+308}] 255 -anchor w -text "BPM" -fill #6f7689 -font {Helvetica 7 bold}
        $c create text [expr {$x0+386}] 255 -anchor e -text $key -fill #3ee08f -font {Helvetica 8 bold}
        # Platter.
        set px [expr {$d eq "A" ? $x0 + 160 : $x0 + 244}]
        set py 392
        set R 112
        $c create oval [expr {$px-$R-8}] [expr {$py-$R-8}] [expr {$px+$R+8}] [expr {$py+$R+8}] -fill #1a1d24 -outline "#2c303b" -width 2
        for {set k 0} {$k < 72} {incr k} {
            set a [expr {$k * 3.14159265 / 36}]
            set r1 [expr {$R + 3}]; set r2 [expr {$R + 7}]
            $c create line [expr {$px + $r1*cos($a)}] [expr {$py + $r1*sin($a)}] [expr {$px + $r2*cos($a)}] [expr {$py + $r2*sin($a)}] -fill #3a3f4c
        }
        $c create oval [expr {$px-$R}] [expr {$py-$R}] [expr {$px+$R}] [expr {$py+$R}] -fill #0c0d10 -outline #000000
        for {set r [expr {$R - 6}]} {$r > 46} {incr r -5} {
            $c create oval [expr {$px-$r}] [expr {$py-$r}] [expr {$px+$r}] [expr {$py+$r}] -outline [expr {$r % 2 ? "#17191f" : "#111317"}]
        }
        # A sheen and the progress ring.
        $c create arc [expr {$px-$R+8}] [expr {$py-$R+8}] [expr {$px+$R-8}] [expr {$py+$R-8}] -start 110 -extent 50 -style arc -outline #2a2e38 -width 10
        $c create arc [expr {$px-$R-14}] [expr {$py-$R-14}] [expr {$px+$R+14}] [expr {$py+$R+14}] -start 90 -extent -60 -style arc -outline $col -width 3 -tags prog$d
        # The label spins: two half pies and a marker.
        set L 44
        $c create arc [expr {$px-$L}] [expr {$py-$L}] [expr {$px+$L}] [expr {$py+$L}] -start 0 -extent 180 -style pieslice -fill $col -outline "" -tags labA$d
        $c create arc [expr {$px-$L}] [expr {$py-$L}] [expr {$px+$L}] [expr {$py+$L}] -start 180 -extent 180 -style pieslice -fill [mix $col #000000 0.55] -outline "" -tags labB$d
        $c create oval [expr {$px-18}] [expr {$py-18}] [expr {$px+18}] [expr {$py+18}] -fill #0c0d10 -outline ""
        $c create oval [expr {$px-5}] [expr {$py-5}] [expr {$px+5}] [expr {$py+5}] -fill #c9ced9 -outline ""
        $c create line 0 0 0 0 -fill #ffffff -width 4 -capstyle round -tags mark$d
        # Pitch fader on the outside edge.
        set fx [expr {$d eq "A" ? $x0 + 370 : $x0 + 34}]
        $c create text $fx 290 -text "TEMPO" -fill #6f7689 -font {Helvetica 7 bold}
        $c create rectangle [expr {$fx-2}] 304 [expr {$fx+2}] 480 -fill #050608 -outline ""
        $c create line [expr {$fx-10}] 392 [expr {$fx+10}] 392 -fill #3ee08f
        rrect $c [expr {$fx-14}] 386 [expr {$fx+14}] 398 3 -fill #d6d9e3 -outline ""
        $c create text $fx 496 -text "±8%" -fill #8b91a5 -font {Helvetica 7 bold}
        # Transport: sync, cue, play.
        set bx [expr {$d eq "A" ? $x0 + 334 : $x0 + 12}]
        rrect $c $bx 512 [expr {$bx+58}] 532 4 -fill [mix #121419 $col 0.85] -outline ""
        $c create text [expr {$bx+29}] 522 -text "SYNC" -fill #0a0b0e -font {Helvetica 8 bold}
        # Beat-phase meter.
        set mx0 [expr {$d eq "A" ? $x0 + 14 : $x0 + 80}]
        for {set k 0} {$k < 4} {incr k} {
            set bx0 [expr {$mx0 + $k * 78}]
            rrect $c $bx0 514 [expr {$bx0+72}] 530 3 -fill #1d2028 -outline "" -tags ph$d$k
        }
        # Cue and play.
        foreach {t i} {CUE 0 PLAY 1} {
            set cx [expr {$x0 + 14 + $i * 60}]
            if {$d eq "B"} { set cx [expr {$x0 + 270 + $i * 60}] }
            $c create oval $cx 542 [expr {$cx+52}] 594 -fill #0a0b0e -outline [expr {$i ? "#3ee08f" : "#ffb020"}] -width 2 -tags [expr {$i ? "play$d" : ""}]
            if {$i} { icon $c play [expr {$cx+27}] 568 #3ee08f 1.2 } else { $c create text [expr {$cx+26}] 568 -text CUE -fill #ffb020 -font {Helvetica 9 bold} }
        }
        set lx [expr {$d eq "A" ? $x0 + 138 : $x0 + 14}]
        foreach {t on} {"HOT CUE" 1 "LOOP" 0 "ROLL" 0 "STEMS" 0} k {0 1 2 3} {
            set tx [expr {$lx + $k * 62}]
            rrect $c $tx 548 [expr {$tx+58}] 566 4 -fill [expr {$on ? "#2a2e39" : "#181a20"}] -outline ""
            $c create text [expr {$tx+29}] 557 -text $t -fill [expr {$on ? "#ffffff" : "#6f7689"}] -font {Helvetica 7 bold}
        }
        $c create text $lx 584 -anchor w -text "Q  1/4   LOOP 4" -fill #6f7689 -font {Helvetica 8 bold}
        # Performance pads.
        set pcols {#ff3b55 #ffb020 #3ee08f #19c8ff #a07bff #ff5fd2 #f4f5f8 #19e0c8}
        for {set k 0} {$k < 8} {incr k} {
            set tx [expr {$x0 + 14 + ($k % 4) * 96}]
            set ty [expr {604 + ($k / 4) * 52}]
            set pc [lindex $pcols $k]
            rrect $c $tx $ty [expr {$tx+88}] [expr {$ty+46}] 6 -fill [mix #121419 $pc 0.22] -outline [mix #121419 $pc 0.6] -tags pad$d$k
            $c create text [expr {$tx+8}] [expr {$ty+10}] -anchor w -text [expr {$k+1}] -fill $pc -font {Helvetica 8 bold}
            $c create text [expr {$tx+44}] [expr {$ty+28}] -text [lindex {Intro Drop Break Vox Build Hook Out Fill} $k] -fill #d6d9e3 -font {Helvetica 9 bold}
        }
        lappend ::dj_decks [list $d $px $py $len]
    }

    # Mixer.
    rrect $c 424 204 856 712 10 -fill #15171d -outline "#1f222b"
    $c create text 640 218 -text "MIXER" -fill #6f7689 -font {Helvetica 8 bold}
    # Spectrum.
    rrect $c 436 230 844 314 6 -fill #0b0c0f -outline ""
    for {set k 0} {$k < 16} {incr k} {
        set x [expr {446 + $k * 24.6}]
        for {set s 0} {$s < 10} {incr s} {
            set yy [expr {304 - $s * 7}]
            $c create rectangle $x [expr {$yy-5}] [expr {$x+19}] $yy -fill #16181e -outline "" -tags [list sp$k.$s]
        }
    }
    set ::dj_spec [lrepeat 16 -1]
    # Channel strips: gain and three EQ knobs per deck.
    foreach d {A B} x {470 810} col [list $cA $cB] {
        $c create text $x 330 -text $d -fill $col -font {Helvetica 11 bold}
        foreach {lbl v} {GAIN 0.62 HI 0.5 MID 0.55 LOW 0.5} i {0 1 2 3} {
            dj_knob $c $x [expr {362 + $i * 54}] 15 $v $col $lbl eq$d$i
        }
    }
    # Filter knobs and FX in the middle.
    foreach d {A B} x {556 724} col [list $cA $cB] {
        dj_knob $c $x 362 17 0.5 #ffffff FILTER flt$d
    }
    rrect $c 600 342 680 382 6 -fill #0b0c0f -outline "#23262f"
    $c create text 640 354 -text "ECHO 1/2" -fill #a07bff -font {Helvetica 8 bold}
    $c create text 640 370 -text "WET 35%" -fill #6f7689 -font {Helvetica 7 bold}
    # VU meters: two columns per deck plus master.
    set ::dj_vu {}
    foreach {x tag} {540 vA0 552 vA1 628 vM0 642 vM1 718 vB0 730 vB1} {
        for {set s 0} {$s < 18} {incr s} {
            set yy [expr {590 - $s * 9}]
            $c create rectangle $x [expr {$yy-7}] [expr {$x+9}] $yy -fill #16181e -outline "" -tags $tag.$s
        }
        set ::dj_vul($tag) -1
    }
    $c create text 635 600 -text "MASTER" -fill #6f7689 -font {Helvetica 7 bold}
    # Channel faders.
    foreach x {596 684} v {0.85 0.78} {
        $c create rectangle [expr {$x-2}] 430 [expr {$x+2}] 590 -fill #050608 -outline ""
        foreach k {0 1 2 3 4} { $c create line [expr {$x-10}] [expr {430 + $k*40}] [expr {$x-5}] [expr {430 + $k*40}] -fill #3a3f4c }
        set fy [expr {590 - 160 * $v}]
        rrect $c [expr {$x-12}] [expr {$fy-8}] [expr {$x+12}] [expr {$fy+8}] 3 -fill #d6d9e3 -outline ""
        $c create line [expr {$x-10}] $fy [expr {$x+10}] $fy -fill #0a0b0e -width 2
    }
    # Crossfader.
    $c create text 640 628 -text "CROSSFADER" -fill #6f7689 -font {Helvetica 7 bold}
    rrect $c 470 646 810 664 9 -fill #050608 -outline "#23262f"
    $c create line 640 640 640 670 -fill #3a3f4c
    $c create rectangle 0 0 0 0 -fill #e9ecf2 -outline #8a90a8 -tags xf
    $c create line 0 0 0 0 -fill #0a0b0e -width 3 -tags xfl
    $c create text 470 690 -anchor w -text "A" -fill $cA -font {Helvetica 9 bold}
    $c create text 810 690 -anchor e -text "B" -fill $cB -font {Helvetica 9 bold}
    $c create text 640 690 -text "CURVE  SMOOTH" -fill #4d5365 -font {Helvetica 7 bold}
    musicAnim $c
}

proc musicAnim {c} {
    set now [el]
    set p [beatPos]
    set pp [expr {max(0.0, $p)}]
    # Waveforms: the strip sits at beat p under the playhead.
    set dx [expr {-($p - $::dj_off) * $::dj_ppb}]
    if {abs($dx) >= 0.5} {
        $c move wfA $dx 0
        $c move wfB $dx 0
        set ::dj_off [expr {$::dj_off - $dx / $::dj_ppb}]
    }
    # Platters: one turn per bar, clockwise.
    set a [expr {-90.0 * $p}]
    foreach dk $::dj_decks {
        lassign $dk d px py len
        $c itemconfigure labA$d -start $a
        $c itemconfigure labB$d -start [expr {$a + 180}]
        set r [expr {$a * 3.14159265 / 180.0}]
        $c coords mark$d [expr {$px + 22 * cos($r)}] [expr {$py - 22 * sin($r)}] [expr {$px + 108 * cos($r)}] [expr {$py - 108 * sin($r)}]
        set pos [expr {($d eq "A" ? 96000 : 41000) + ($now - $::dj_start)}]
        $c itemconfigure prog$d -extent [expr {-360.0 * $pos / ($len * 1000.0)}]
        set rem [expr {max(0, $len * 1000 - $pos)}]
        $c itemconfigure time$d -text [format "-%d:%04.1f" [expr {$rem / 60000}] [expr {($rem % 60000) / 1000.0}]]
        # Beat-phase meter: the beat of the bar lights.
        set bb [expr {$p < 0 ? -1 : int(floor($p)) % 4}]
        set fr [expr {$p - floor($p)}]
        for {set k 0} {$k < 4} {incr k} {
            set col [expr {$d eq "A" ? "#19c8ff" : "#ff8a1f"}]
            if {$k == $bb} { set f [mix #ffffff $col [expr {min(1.0, $fr * 3)}]] } elseif {$k < $bb} { set f [mix #1d2028 $col 0.35] } else { set f #1d2028 }
            $c itemconfigure ph$d$k -fill $f
        }
    }
    # Pads: deck A plays its hot cues on the kicks, deck B on snares.
    set fk [beatFlash kicks $now 200.0]
    set fs [beatFlash snares $now 220.0]
    set pcols {#ff3b55 #ffb020 #3ee08f #19c8ff #a07bff #ff5fd2 #f4f5f8 #19e0c8}
    set bb [expr {$p < 0 ? 0 : int(floor($p)) % 4}]
    set bar [expr {$p < 0 ? 0 : int(floor($p / 4)) % 2}]
    for {set k 0} {$k < 8} {incr k} {
        set pc [lindex $pcols $k]
        set ka [expr {$k == $bar * 4 + $bb ? $fk : 0.0}]
        set kb [expr {$k == (($bb / 2) % 2) * 4 + $bar * 2 + 1 ? $fs : 0.0}]
        $c itemconfigure padA$k -fill [mix [mix #121419 $pc 0.22] $pc $ka]
        $c itemconfigure padB$k -fill [mix [mix #121419 $pc 0.22] $pc $kb]
    }
    $c itemconfigure playA -width [expr {2 + 3 * $fk}]
    $c itemconfigure playB -width [expr {2 + 3 * $fk}]
    # Meters from the loudness.
    set env [djEnv $p]
    foreach {tag lv} [list vA0 $env vA1 [expr {$env*0.95}] vM0 [expr {$env*0.98}] vM1 [expr {$env*0.93}] vB0 [expr {$env*0.88}] vB1 [expr {$env*0.84}]] {
        set n [expr {int(round(min(1.0, $lv) * 18))}]
        if {$n == $::dj_vul($tag)} continue
        set ::dj_vul($tag) $n
        for {set s 0} {$s < 18} {incr s} {
            set on [expr {$s < $n}]
            set col [expr {$s >= 15 ? "#ff3b55" : ($s >= 12 ? "#ffb020" : "#3ee08f")}]
            $c itemconfigure $tag.$s -fill [expr {$on ? $col : "#16181e"}]
        }
    }
    # Spectrum from the bands.
    set k 0
    foreach v [djBands $p] {
        set n [expr {int(round(max(0.0, min(1.0, $v)) * 10))}]
        if {$n != [lindex $::dj_spec $k]} {
            lset ::dj_spec $k $n
            for {set s 0} {$s < 10} {incr s} {
                set col [expr {$s < $n ? [mix #19c8ff #a07bff [expr {$s / 9.0}]] : "#16181e"}]
                $c itemconfigure sp$k.$s -fill $col
            }
        }
        incr k
    }
    # Crossfader rides over 16 beats; filters and EQ breathe with the bar.
    set xv [expr {0.5 + 0.32 * sin($pp * 3.14159265 / 8.0)}]
    set xx [expr {478 + 324 * $xv}]
    $c coords xf [expr {$xx-14}] 642 [expr {$xx+14}] 668
    $c coords xfl $xx 646 $xx 664
    dj_setknob $c fltA 556 362 17 [expr {0.5 + 0.25 * sin($pp * 3.14159265 / 4.0)}]
    dj_setknob $c fltB 724 362 17 [expr {0.5 - 0.2 * sin($pp * 3.14159265 / 8.0)}]
    dj_setknob $c eqB3 810 524 15 [expr {0.5 - 0.35 * (1 - $xv)}]
    $c itemconfigure recdot -fill [expr {int(floor($pp)) % 2 ? "#5a1420" : "#ff3b55"}]
    set ms [expr {$now - $::dj_start + 1834000}]
    $c itemconfigure clock -text [format "%02d:%02d:%02d" [expr {$ms / 3600000}] [expr {($ms / 60000) % 60}] [expr {($ms / 1000) % 60}]]
    $c coords cpu 926 19 [expr {944 + 8 * $env}] 25
    later 16 [list musicAnim $c]
}
