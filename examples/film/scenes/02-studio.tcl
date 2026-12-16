# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 2. Create: a studio for beats. A concept mock-up: it looks like an app and only
# plays a demo.

# The mean of bands A to B.
proc studio_b {bands a b} { set t 0.0; for {set k $a} {$k <= $b} {incr k} { set t [expr {$t + [lindex $bands $k]}] }; expr {$t / ($b - $a + 1)} }
# Step x position in the sequencer grid.
proc studio_sx {s} { expr {336 + $s * 44 + ($s / 4) * 5} }

# A rotary knob: a track arc, a value arc, a cap, and a pointer.
proc studio_knob {c x y r val col label {tag ""}} {
    $c create oval [expr {$x-$r-3}] [expr {$y-$r-3}] [expr {$x+$r+3}] [expr {$y+$r+3}] -fill #14151b -outline ""
    $c create arc [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] -start -45 -extent 270 -style arc -outline #343846 -width 3
    $c create arc [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] -start 225 -extent [expr {-270.0 * $val}] -style arc -outline $col -width 3 -tags [list ${tag}arc]
    set ri [expr {$r - 5}]
    $c create oval [expr {$x-$ri}] [expr {$y-$ri}] [expr {$x+$ri}] [expr {$y+$ri}] -fill #3a3e4c -outline #4a4f60
    set a [expr {(225.0 - 270.0 * $val) * 3.14159265 / 180.0}]
    $c create line $x $y [expr {$x + $ri * cos($a)}] [expr {$y - $ri * sin($a)}] -fill #f0f2f8 -width 2 -capstyle round -tags [list ${tag}ptr]
    if {$label ne ""} { $c create text $x [expr {$y+$r+10}] -text $label -fill #8b91a5 -font {Helvetica 8 bold} }
}
proc studio_setknob {c tag x y r val} {
    $c itemconfigure ${tag}arc -extent [expr {-270.0 * $val}]
    set ri [expr {$r - 5}]
    set a [expr {(225.0 - 270.0 * $val) * 3.14159265 / 180.0}]
    $c coords ${tag}ptr $x $y [expr {$x + $ri * cos($a)}] [expr {$y - $ri * sin($a)}]
}
# A small square toggle button with a letter.
proc studio_btn {c x y t on col} {
    rrect $c $x $y [expr {$x+18}] [expr {$y+16}] 3 -fill [expr {$on ? $col : "#2c2f3b"}] -outline ""
    $c create text [expr {$x+9}] [expr {$y+8}] -text $t -fill [expr {$on ? "#111216" : "#9aa0b4"}] -font {Helvetica 8 bold}
}

proc sceneStudio {} {
    set c [stage #1b1d24]
    set ::studio_cols {#ff6b6b #feca57 #48dbfb #1dd1a1 #a29bfe}
    # Title and transport bar.
    vgrad $c 0 0 1280 48 #2a2d37 #1f2129 4
    $c create line 0 48 1280 48 -fill #0e0f13
    foreach x {18 36 54} col {#ff5f57 #febc2e #28c840} { $c create oval [expr {$x-6}] 18 [expr {$x+6}] 30 -fill $col -outline "" }
    $c create text 76 24 -anchor w -text "Pulsebox" -fill #f2f3f7 -font {Helvetica 14 bold}
    $c create text 176 24 -anchor w -text "Night Shift - Beat 07" -fill #8b91a5 -font {Helvetica 11}
    # Transport buttons.
    set x 400
    foreach k {rew stop play rec loop} {
        rrect $c $x 10 [expr {$x+34}] 38 6 -fill [expr {$k eq "play" ? "#1dd1a1" : "#353845"}] -outline ""
        set cx [expr {$x+17}]
        switch $k {
            rew  { icon $c prev $cx 24 #d6d9e3 0.75 }
            stop { $c create rectangle [expr {$cx-5}] 19 [expr {$cx+5}] 29 -fill #d6d9e3 -outline "" }
            play { icon $c play $cx 24 #10121a 0.8 }
            rec  { $c create oval [expr {$cx-6}] 18 [expr {$cx+6}] 30 -fill #ff4d6d -outline "" }
            loop { $c create arc [expr {$cx-8}] 17 [expr {$cx+8}] 31 -start 30 -extent 300 -style arc -outline #feca57 -width 2 }
        }
        incr x 40
    }
    # LCD display.
    rrect $c 612 7 900 41 7 -fill #0d1512 -outline #2c3a33
    $c create text 628 24 -anchor w -text "001.1.1" -fill #7dffb8 -font {Courier 18 bold} -tags lcdpos
    foreach {lx t s} [list 760 [format %.2f $::beat(bpm)] BPM 822 "4/4" SIG 866 "Am" KEY] {
        $c create text $lx 19 -text $t -fill #7dffb8 -font {Courier 12 bold}
        $c create text $lx 34 -text $s -fill #3f7a5c -font {Helvetica 7 bold}
    }
    # CPU and master meters.
    $c create text 936 24 -anchor w -text "CPU" -fill #8b91a5 -font {Helvetica 8 bold}
    rrect $c 962 19 1040 29 4 -fill #12131a -outline ""
    $c create rectangle 964 21 990 27 -fill #48dbfb -outline "" -tags cpu
    $c create text 1060 24 -anchor w -text "OUT" -fill #8b91a5 -font {Helvetica 8 bold}
    foreach y {16 27} i {0 1} {
        $c create rectangle 1088 $y 1250 [expr {$y+6}] -fill #12131a -outline ""
        hgrad $c 1088 $y 1250 [expr {$y+6}] #1dd1a1 #ff6b6b 18 -tags mgr$i
        $c create rectangle 1088 $y 1250 [expr {$y+6}] -fill #12131a -outline "" -tags mcov$i
    }
    # Tool strip.
    $c create rectangle 0 49 1280 76 -fill #23252e -outline ""
    $c create line 0 76 1280 76 -fill #121318
    set x 14
    foreach t {Pattern Song Mixer Piano Automation} on {1 0 0 0 0} {
        set w [expr {[font measure {Helvetica 9 bold} $t] + 20}]
        rrect $c $x 54 [expr {$x+$w}] 72 5 -fill [expr {$on ? "#3d4152" : "#23252e"}] -outline ""
        $c create text [expr {$x+$w/2}] 63 -text $t -fill [expr {$on ? "#ffffff" : "#8b91a5"}] -font {Helvetica 9 bold}
        incr x [expr {$w + 4}]
    }
    foreach {lx t} {1010 "Snap 1/16" 1100 "Swing 12%" 1190 "Quantize"} {
        rrect $c $lx 54 [expr {$lx+80}] 72 5 -fill #2c2f3b -outline ""
        $c create text [expr {$lx+40}] 63 -text $t -fill #c6cad6 -font {Helvetica 8 bold}
    }
    # Browser panel.
    $c create rectangle 0 77 196 470 -fill #20222a -outline ""
    $c create line 196 77 196 470 -fill #111217
    rrect $c 10 86 186 108 6 -fill #15161c -outline ""
    icon $c search 26 97 #6d7385 0.8
    $c create text 40 97 -anchor w -text "Search sounds" -fill #6d7385 -font {Helvetica 9}
    set y 124
    foreach {t d} {"Drums" 1 "  Kicks" 0 "  Snares" 0 "  Hats" 0 "Bass" 1 "Synths" 1 "  Leads" 0 "  Pads" 0 "Loops" 1 "FX" 1 "Vocals" 1} {
        if {$t eq "  Kicks"} { rrect $c 8 [expr {$y-10}] 188 [expr {$y+10}] 4 -fill #353a4b -outline "" }
        if {$d} { $c create polygon 14 [expr {$y-3}] 22 [expr {$y-3}] 18 [expr {$y+3}] -fill #6d7385 -outline "" }
        $c create rectangle 28 [expr {$y-5}] 38 [expr {$y+5}] -fill [expr {$d ? "#feca57" : "#5a6075"}] -outline ""
        $c create text 44 $y -anchor w -text [string trim $t] -fill [expr {$d ? "#e4e6ee" : "#a9aebd"}] -font [expr {$d ? {Helvetica 9 bold} : {Helvetica 9}}]
        incr y 22
    }
    $c create line 10 [expr {$y-4}] 186 [expr {$y-4}] -fill #2e313c
    foreach t {"Kick Deep 04.wav" "Kick Tape 11.wav" "Kick Sub 02.wav"} i {0 1 2} {
        set yy [expr {$y + 10 + $i * 34}]
        $c create text 14 $yy -anchor w -text $t -fill #c6cad6 -font {Helvetica 8}
        for {set k 0} {$k < 40} {incr k} {
            set h [expr {7.0 * exp(-$k / (6.0 + $i * 3)) * abs(sin($k * 1.7 + $i)) + 0.6}]
            $c create line [expr {14 + $k * 4}] [expr {$yy+18-$h}] [expr {14 + $k * 4}] [expr {$yy+18+$h}] -fill #4c7cc9
        }
    }
    # Sequencer: ruler, track headers, and steps.
    $c create rectangle 197 77 1074 470 -fill #1b1d24 -outline ""
    $c create rectangle 336 80 1062 100 -fill #22242d -outline ""
    for {set s 0} {$s < 16} {incr s} {
        set x [studio_sx $s]
        $c create text [expr {$x+20}] 90 -text [expr {$s+1}] -fill [expr {$s % 4 == 0 ? "#e4e6ee" : "#6d7385"}] -font {Helvetica 8 bold}
    }
    $c create text 206 90 -anchor w -text "PATTERN A  1 bar" -fill #8b91a5 -font {Helvetica 8 bold}
    set rows {Kick Snare "Hi-hat" Bass Lead}
    set subs {"Deep 04" "Crack 2" "Closed" "Sub Saw" "Glass Pluck"}
    set pat {
        {1 0 0 0 1 0 0 0 1 0 0 0 1 0 0 0}
        {0 0 0 0 1 0 0 0 0 0 0 0 1 0 0 0}
        {1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1}
        {1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 1}
        {1 0 0 1 0 0 1 0 1 0 0 1 0 1 0 0}
    }
    set ::studio_pat $pat
    for {set r 0} {$r < 5} {incr r} {
        set y [expr {108 + $r * 60}]
        set col [lindex $::studio_cols $r]
        rrect $c 204 $y 328 [expr {$y+52}] 6 -fill #262833 -outline ""
        $c create rectangle 204 [expr {$y+6}] 208 [expr {$y+46}] -fill $col -outline ""
        $c create text 216 [expr {$y+14}] -anchor w -text [lindex $rows $r] -fill #f0f2f8 -font {Helvetica 10 bold}
        $c create text 216 [expr {$y+29}] -anchor w -text [lindex $subs $r] -fill #7d8396 -font {Helvetica 8}
        studio_btn $c 216 [expr {$y+33}] M 0 #feca57
        studio_btn $c 238 [expr {$y+33}] S [expr {$r == 4}] #48dbfb
        studio_knob $c 308 [expr {$y+24}] 10 [expr {0.45 + 0.1 * $r}] $col ""
        # Light the row LED when it triggers.
        $c create oval 290 [expr {$y+8}] 296 [expr {$y+14}] -fill #2c2f3b -outline "" -tags led$r
        for {set s 0} {$s < 16} {incr s} {
            set x [studio_sx $s]
            set on [lindex $pat $r $s]
            set base [expr {($s / 4) % 2 ? "#272a35" : "#2d303c"}]
            if {$on} {
                set vel [expr {0.55 + 0.45 * abs(sin($s * 1.3 + $r))}]
                rrect $c $x $y [expr {$x+40}] [expr {$y+52}] 5 -fill [mix $base $col [expr {0.35 + 0.65 * $vel}]] -outline "" -tags [list c$r.$s]
                $c create rectangle [expr {$x+5}] [expr {$y+46}] [expr {$x+5+30*$vel}] [expr {$y+48}] -fill #ffffff -stipple gray50 -outline ""
            } else {
                rrect $c $x $y [expr {$x+40}] [expr {$y+52}] 5 -fill $base -outline "" -tags [list c$r.$s]
            }
        }
    }
    $c create rectangle 0 0 0 0 -fill #ffffff -outline "" -stipple gray25 -tags head
    $c create line 0 0 0 0 -fill #ffffff -width 2 -tags headline
    # Bass note lane.
    $c create text 206 425 -anchor w -text "NOTES  Bass" -fill #8b91a5 -font {Helvetica 8 bold}
    $c create rectangle 336 410 1062 462 -fill #15161c -outline ""
    foreach n {414 427 440 453} { $c create line 336 $n 1062 $n -fill #1f2129 }
    set notes {0 0 2 2 3 3 5 5 0 0 2 2 7 7 5 3}
    for {set s 0} {$s < 16} {incr s} {
        if {[lindex $pat 3 $s]} {
            set x [studio_sx $s]
            set ny [expr {456 - [lindex $notes $s] * 5.5}]
            rrect $c [expr {$x+2}] [expr {$ny-4}] [expr {$x+38}] [expr {$ny+3}] 3 -fill #1dd1a1 -outline ""
        }
    }
    # Inspector: lead synth.
    $c create rectangle 1075 77 1280 470 -fill #20222a -outline ""
    $c create line 1075 77 1075 470 -fill #111217
    $c create text 1088 94 -anchor w -text "LEAD  Glass Pluck" -fill #f0f2f8 -font {Helvetica 10 bold}
    $c create text 1088 110 -anchor w -text "Wavetable synth" -fill #7d8396 -font {Helvetica 8}
    rrect $c 1086 120 1270 196 6 -fill #15161c -outline ""
    set pts {}
    for {set k 0} {$k <= 60} {incr k} { lappend pts [expr {1092 + $k * 2.95}] [expr {158 - 26 * sin($k * 0.21) * (0.6 + 0.4 * cos($k * 0.07))}] }
    $c create line $pts -fill #a29bfe -width 2 -smooth 1 -tags wave
    $c create text 1094 128 -anchor nw -text "OSC A  Saw > Glass" -fill #6d7385 -font {Helvetica 7 bold}
    set ::studio_knobs {}
    foreach {lbl v col} {CUTOFF 0.62 #a29bfe RES 0.35 #a29bfe DRIVE 0.2 #ff6b6b MIX 0.8 #48dbfb} i {0 1 2 3} {
        set kx [expr {1104 + $i * 48}]
        studio_knob $c $kx 228 15 $v $col $lbl k$i
        lappend ::studio_knobs [list k$i $kx 228 15 $v]
    }
    # ADSR envelope.
    $c create text 1088 270 -anchor w -text "AMP ENVELOPE" -fill #8b91a5 -font {Helvetica 8 bold}
    rrect $c 1086 280 1270 360 6 -fill #15161c -outline ""
    $c create polygon 1094 352 1114 290 1150 318 1220 318 1262 352 -fill #2c2a4a -outline ""
    $c create line 1094 352 1114 290 1150 318 1220 318 1262 352 -fill #a29bfe -width 2
    foreach {px py} {1114 290 1150 318 1220 318} { $c create oval [expr {$px-4}] [expr {$py-4}] [expr {$px+4}] [expr {$py+4}] -fill #ffffff -outline "" }
    $c create oval 0 0 0 0 -fill #feca57 -outline "" -tags envdot
    foreach t {A D S R} v {"4 ms" "180 ms" "-6 dB" "320 ms"} i {0 1 2 3} {
        set kx [expr {1104 + $i * 48}]
        $c create text $kx 376 -text $t -fill #8b91a5 -font {Helvetica 8 bold}
        $c create text $kx 390 -text $v -fill #e4e6ee -font {Helvetica 8}
    }
    $c create text 1088 418 -anchor w -text "FILTER" -fill #8b91a5 -font {Helvetica 8 bold}
    rrect $c 1086 426 1270 462 6 -fill #15161c -outline ""
    $c create line 0 0 0 0 -fill #48dbfb -width 2 -smooth 1 -tags filt
    # Mixer.
    $c create rectangle 0 472 1280 720 -fill #17181e -outline ""
    $c create line 0 472 1280 472 -fill #0e0f13
    $c create text 16 490 -anchor w -text "MIXER" -fill #f0f2f8 -font {Helvetica 10 bold}
    set names {Kick Snare Hat Bass Lead Pad FX Vox}
    set cols [concat $::studio_cols #ff9ff3 #54a0ff #c8d6e5]
    for {set i 0} {$i < 9} {incr i} {
        set x [expr {16 + $i * 118}]
        set master [expr {$i == 8}]
        set col [expr {$master ? "#f0f2f8" : [lindex $cols $i]}]
        shadow $c $x 504 [expr {$x+108}] 706 8 #17181e 6
        rrect $c $x 504 [expr {$x+108}] 706 8 -fill [expr {$master ? "#2a2d38" : "#22242d"}] -outline ""
        $c create rectangle [expr {$x+8}] 508 [expr {$x+100}] 511 -fill $col -outline ""
        $c create text [expr {$x+54}] 524 -text [expr {$master ? "MASTER" : [lindex $names $i]}] -fill #f0f2f8 -font {Helvetica 9 bold}
        studio_knob $c [expr {$x+30}] 552 11 [expr {0.5 + 0.2 * sin($i * 2.1)}] $col PAN
        studio_knob $c [expr {$x+78}] 552 11 [expr {0.3 + 0.25 * abs(cos($i))}] #48dbfb SEND
        # Fader track and scale.
        $c create rectangle [expr {$x+26}] 584 [expr {$x+30}] 680 -fill #0f1014 -outline ""
        foreach {dy db} {0 +6 24 0 48 -12 72 -24 96 -inf} { $c create text [expr {$x+12}] [expr {584+$dy}] -text $db -fill #5a6075 -font {Helvetica 6} }
        set fy [expr {604 + 10 * sin($i * 1.7)}]
        rrect $c [expr {$x+18}] $fy [expr {$x+38}] [expr {$fy+12}] 3 -fill #d6d9e3 -outline "" -tags fad$i
        # Stereo meter.
        foreach k {0 1} {
            set mx [expr {$x + 56 + $k * 10}]
            $c create rectangle $mx 584 [expr {$mx+7}] 680 -fill #0f1014 -outline ""
            vgrad $c $mx 584 [expr {$mx+7}] 680 #ff6b6b #1dd1a1 6
            $c create rectangle $mx 584 [expr {$mx+7}] 680 -fill #0f1014 -outline "" -tags mc$i.$k
            $c create line $mx 680 [expr {$mx+7}] 680 -fill #ffffff -tags pk$i.$k
        }
        $c create text [expr {$x+92}] 632 -text [format "%.1f" [expr {-3.0 - 2 * abs(sin($i))}]] -fill #8b91a5 -font {Helvetica 7} -angle 90
        studio_btn $c [expr {$x+12}] 688 M 0 #feca57
        studio_btn $c [expr {$x+34}] 688 S 0 #48dbfb
        if {!$master} { studio_btn $c [expr {$x+56}] 688 R [expr {$i == 4}] #ff4d6d }
        set ::studio_lv($i) 0.0
        set ::studio_pk($i) 0.0
    }
    # Spectrum on the right of the mixer.
    rrect $c 1086 504 1270 650 8 -fill #22242d -outline ""
    $c create text 1096 518 -anchor w -text "SPECTRUM" -fill #8b91a5 -font {Helvetica 8 bold}
    rrect $c 1094 528 1262 642 4 -fill #12131a -outline ""
    for {set k 0} {$k < 28} {incr k} {
        set bx [expr {1098 + $k * 5.9}]
        $c create rectangle $bx 640 [expr {$bx+4}] 640 -fill [mix #48dbfb #a29bfe [expr {$k/27.0}]] -outline "" -tags sp$k
    }
    set ::studio_last -1
    studioAnim $c
}

# Each frame is computed from the beat clock of the soundtrack: the
# playhead steps on its sixteenth notes, kicks and snares flash the pads,
# and the meters follow its loudness and bands.
proc studioAnim {c} {
    set now [el]
    set p [beatPos]
    set q [expr {$p < 0 ? 0.0 : $p * 4}]
    set st [expr {int(floor($q))}]
    set s [expr {$st % 16}]
    set frac [expr {$p < 0 ? 0.0 : $q - $st}]
    set x [studio_sx $s]
    set fk [beatFlash kicks $now 160.0]
    set fs [beatFlash snares $now 180.0]
    if {$s != $::studio_last} {
        set ps [expr {$::studio_last < 0 ? 15 : $::studio_last}]
        set ::studio_last $s
        for {set r 2} {$r < 5} {incr r} {
            set col [lindex $::studio_cols $r]
            set pb [expr {($ps / 4) % 2 ? "#272a35" : "#2d303c"}]
            $c itemconfigure c$r.$ps -fill [expr {[lindex $::studio_pat $r $ps] ? [mix $pb $col 0.8] : $pb}]
            if {[lindex $::studio_pat $r $s]} {
                $c itemconfigure c$r.$s -fill [mix $col #ffffff 0.45]
                $c itemconfigure led$r -fill $col
            } else {
                $c itemconfigure led$r -fill #2c2f3b
            }
        }
        $c itemconfigure lcdpos -text [format "%03d.%d.%d" [expr {$st / 16 + 1}] [expr {$s / 4 + 1}] [expr {$s % 4 + 1}]]
    }
    # Kick and snare rows flash on the onsets of the music.
    foreach r {0 1} f [list $fk $fs] {
        set col [lindex $::studio_cols $r]
        for {set k 0} {$k < 16} {incr k} {
            if {![lindex $::studio_pat $r $k]} continue
            set pb [expr {($k / 4) % 2 ? "#272a35" : "#2d303c"}]
            set base [mix $pb $col 0.8]
            $c itemconfigure c$r.$k -fill [expr {$k == $s ? [mix $base #ffffff [expr {0.6 * $f}]] : $base}]
        }
        $c itemconfigure led$r -fill [mix #2c2f3b $col $f]
    }
    # Playhead: the block on the step, the line glides through it.
    set hx [expr {$x + $frac * 40}]
    $c coords head $x 106 [expr {$x+40}] 410
    $c coords headline $hx 80 $hx 462
    # Meters from the loudness and the bands of the music.
    set env [djEnv $p]
    set bands [djBands $p]
    set lv(0) [expr {[studio_b $bands 0 1] * (0.5 + 0.5 * $fk)}]
    set lv(1) [expr {[studio_b $bands 5 7] * (0.4 + 0.6 * $fs)}]
    set lv(2) [studio_b $bands 12 15]
    set lv(3) [studio_b $bands 1 3]
    set lv(4) [studio_b $bands 7 10]
    set lv(5) [expr {[studio_b $bands 4 6] * 0.8}]
    set lv(6) [expr {[studio_b $bands 10 12] * 0.7}]
    set lv(7) [expr {[studio_b $bands 8 9] * 0.6}]
    set lv(8) $env
    for {set i 0} {$i < 9} {incr i} {
        set x0 [expr {16 + $i * 118}]
        set l0 [expr {max(0.0, min(1.0, $lv($i)))}]
        if {$l0 > $::studio_pk($i)} { set ::studio_pk($i) $l0 } else { set ::studio_pk($i) [expr {max($l0, $::studio_pk($i) - 0.01)}] }
        foreach k {0 1} {
            set l [expr {$l0 * (0.92 + 0.08 * $k)}]
            set mx [expr {$x0 + 56 + $k * 10}]
            $c coords mc$i.$k $mx 584 [expr {$mx+7}] [expr {680 - 96 * $l}]
            set py [expr {680 - 96 * $::studio_pk($i)}]
            $c coords pk$i.$k $mx $py [expr {$mx+7}] $py
        }
    }
    set m [expr {min(1.0, $env)}]
    $c coords mcov0 [expr {1088 + 162 * $m}] 16 1250 22
    $c coords mcov1 [expr {1088 + 158 * $m}] 27 1250 33
    $c coords cpu 964 21 [expr {964 + 22 + 14 * $env}] 27
    # Spectrum: 28 bars over the 16 bands.
    for {set k 0} {$k < 28} {incr k} {
        set f [expr {$k * 15.0 / 27}]
        set i [expr {int($f)}]; set j [expr {min(15, $i + 1)}]
        set e [expr {[lindex $bands $i] * (1 - ($f - $i)) + [lindex $bands $j] * ($f - $i)}]
        set h [expr {max(2.0, min(108.0, 104 * $e))}]
        set bx [expr {1098 + $k * 5.9}]
        $c coords sp$k $bx [expr {640 - $h}] [expr {$bx+4}] 640
    }
    # Cutoff knob sweeps over two bars; wave and filter curve follow.
    set pp [expr {max(0.0, $p)}]
    set cut [expr {0.5 + 0.35 * sin($pp * 3.14159265 / 4.0)}]
    studio_setknob $c k0 1104 228 15 $cut
    set fx [expr {1100 + 150 * $cut}]
    $c coords filt 1090 446 [expr {$fx-40}] 446 [expr {$fx-6}] 438 $fx 434 [expr {$fx+10}] 450 [expr {$fx+30}] 460 1266 461
    set pts {}
    for {set k 0} {$k <= 30} {incr k} { lappend pts [expr {1092 + $k * 5.9}] [expr {158 - 26 * sin($k * 0.42 + $pp * 3.14159265) * (0.4 + 0.6 * $cut) * (0.6 + 0.4 * cos($k * 0.14))}] }
    $c coords wave $pts
    # Envelope dot rides the curve once per beat.
    set t [expr {$pp - floor($pp)}]
    if {$t < 0.15} { set ex [expr {1094 + 20 * $t / 0.15}]; set ey [expr {352 - 62 * $t / 0.15}] } elseif {$t < 0.35} { set u [expr {($t - 0.15) / 0.2}]; set ex [expr {1114 + 36 * $u}]; set ey [expr {290 + 28 * $u}] } elseif {$t < 0.8} { set ex [expr {1150 + 70 * ($t - 0.35) / 0.45}]; set ey 318 } else { set u [expr {($t - 0.8) / 0.2}]; set ex [expr {1220 + 42 * $u}]; set ey [expr {318 + 34 * $u}] }
    $c coords envdot [expr {$ex-4}] [expr {$ey-4}] [expr {$ex+4}] [expr {$ey+4}]
    later 16 [list studioAnim $c]
}
