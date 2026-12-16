# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 3. Edit: a video editor. A concept mock-up: it looks like an app and only
# plays a demo.

# A small landscape thumbnail from a seed: sky, sun, hills.
proc video_thumb {c x y w h seed {tag ""}} {
    set hu [expr {fmod(0.55 + $seed * 0.173, 1.0)}]
    set step [expr {max(2, int($h / 6))}]
    for {set k 0} {$k < $h} {incr k $step} {
        $c create rectangle $x [expr {$y+$k}] [expr {$x+$w}] [expr {$y+min($h,$k+$step)}] -fill [mix [hsv $hu 0.55 0.85] [hsv [expr {$hu+0.4}] 0.6 0.95] [expr {$k/double($h)}]] -outline "" -tags $tag
    }
    set sx [expr {$x + $w * (0.3 + 0.4 * fmod($seed * 0.37, 1.0))}]
    set r [expr {$h * 0.14}]
    $c create oval [expr {$sx-$r}] [expr {$y+$h*0.45-$r}] [expr {$sx+$r}] [expr {$y+$h*0.45+$r}] -fill [hsv 0.12 0.5 1.0] -outline "" -tags $tag
    $c create polygon $x [expr {$y+$h}] $x [expr {$y+$h*0.7}] [expr {$x+$w*0.35}] [expr {$y+$h*(0.5+0.1*($seed%3))}] [expr {$x+$w*0.7}] [expr {$y+$h*0.72}] [expr {$x+$w}] [expr {$y+$h*0.6}] [expr {$x+$w}] [expr {$y+$h}] -fill [hsv [expr {$hu+0.5}] 0.5 0.25] -outline "" -tags $tag
}
# A color wheel with a puck.
proc video_wheel {c x y r label tag} {
    for {set k 0} {$k < 24} {incr k} {
        $c create arc [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] -start [expr {$k * 15}] -extent 16 -style pieslice -fill [hsv [expr {$k/24.0}] 0.55 0.75] -outline ""
    }
    set ri [expr {$r * 0.62}]
    $c create oval [expr {$x-$ri}] [expr {$y-$ri}] [expr {$x+$ri}] [expr {$y+$ri}] -fill #2a2b30 -outline ""
    $c create line [expr {$x-4}] $y [expr {$x+4}] $y -fill #6a6d75
    $c create line $x [expr {$y-4}] $x [expr {$y+4}] -fill #6a6d75
    $c create oval [expr {$x-4}] [expr {$y-4}] [expr {$x+4}] [expr {$y+4}] -outline #ffffff -width 2 -tags $tag
    $c create text $x [expr {$y+$r+12}] -text $label -fill #9aa0a6 -font {Helvetica 8 bold}
}

proc sceneVideo {} {
    set c [stage #1c1d21]
    # Menu bar.
    $c create rectangle 0 0 1280 30 -fill #141518 -outline ""
    $c create text 14 15 -anchor w -text "Framewright" -fill #f1f3f4 -font {Helvetica 10 bold}
    set x 110
    foreach m {File Edit Clip Mark View Playback Window Help} { $c create text $x 15 -anchor w -text $m -fill #aeb2b8 -font {Helvetica 9}; incr x [expr {[font measure {Helvetica 9} $m] + 18}] }
    $c create text 640 15 -text "Coastline - Final Cut v3" -fill #8a8e96 -font {Helvetica 9 bold}
    $c create text 1266 15 -anchor e -text "Saved 12:04" -fill #6a6d75 -font {Helvetica 8}
    # Workspace tabs.
    vgrad $c 0 30 1280 64 #26272c #202125 4
    $c create line 0 64 1280 64 -fill #111215
    set x 470
    foreach t {Media Cut Edit Fusion Color Audio Deliver} {
        set on [expr {$t eq "Edit"}]
        set w [expr {[font measure {Helvetica 9 bold} $t] + 26}]
        if {$on} { rrect $c $x 36 [expr {$x+$w}] 58 6 -fill #3a3c44 -outline "" }
        $c create text [expr {$x+$w/2}] 47 -text $t -fill [expr {$on ? "#ffffff" : "#8a8e96"}] -font {Helvetica 9 bold}
        incr x [expr {$w + 4}]
    }
    foreach {tx t} {14 "Media Pool" 110 "Effects" 176 "Index"} { $c create text $tx 47 -anchor w -text $t -fill #aeb2b8 -font {Helvetica 9} }
    foreach {tx t} {1110 "Mixer" 1160 "Metadata" 1226 "Inspector"} { $c create text $tx 47 -anchor w -text $t -fill [expr {$t eq "Inspector" ? "#4fa3ff" : "#aeb2b8"}] -font {Helvetica 9} }
    # Media pool.
    rrect $c 6 70 302 468 6 -fill #26272c -outline ""
    $c create text 18 86 -anchor w -text "Master  >  Day 2" -fill #c9ccd1 -font {Helvetica 9 bold}
    icon $c search 286 86 #8a8e96 0.7
    set clips {"A001_C004" "A001_C007" "DRONE_012" "A002_C001" "B_ROLL_03" "SUNSET_TL" "INT_CAFE" "A003_C010" "VO_take2"}
    set durs {"00:12" "00:31" "01:04" "00:08" "00:46" "02:10" "00:19" "00:27" "00:52"}
    for {set i 0} {$i < 9} {incr i} {
        set x [expr {16 + ($i % 3) * 96}]; set y [expr {100 + ($i / 3) * 96}]
        if {$i == 2} { rrect $c [expr {$x-4}] [expr {$y-4}] [expr {$x+90}] [expr {$y+84}] 5 -fill #3b4f6e -outline "" }
        if {$i == 8} {
            $c create rectangle $x $y [expr {$x+86}] [expr {$y+50}] -fill #1a2a22 -outline ""
            for {set k 0} {$k < 40} {incr k} { set h [expr {2 + 16 * abs(sin($k * 0.9)) * abs(cos($k * 0.21))}]; $c create line [expr {$x+3+$k*2}] [expr {$y+25-$h}] [expr {$x+3+$k*2}] [expr {$y+25+$h}] -fill #50c878 }
        } else {
            video_thumb $c $x $y 86 50 [expr {$i * 3 + 1}]
        }
        rrect $c [expr {$x+52}] [expr {$y+38}] [expr {$x+84}] [expr {$y+48}] 3 -fill #000000 -outline ""
        $c create text [expr {$x+68}] [expr {$y+43}] -text [lindex $durs $i] -fill #ffffff -font {Helvetica 6 bold}
        $c create text $x [expr {$y+62}] -anchor w -text [lindex $clips $i] -fill #c9ccd1 -font {Helvetica 8}
        $c create text $x [expr {$y+75}] -anchor w -text [expr {$i == 8 ? "48 kHz  stereo" : "3840x2160  24p"}] -fill #6a6d75 -font {Helvetica 7}
    }
    $c create text 18 450 -anchor w -text "9 clips   2 bins" -fill #6a6d75 -font {Helvetica 8}
    # Viewer.
    rrect $c 308 70 950 468 6 -fill #141518 -outline ""
    $c create text 320 84 -anchor w -text "Timeline 1" -fill #c9ccd1 -font {Helvetica 9 bold}
    $c create text 938 84 -anchor e -text "Fit   3840x2160   23.976" -fill #8a8e96 -font {Helvetica 8}
    set vx0 326; set vy0 96; set vx1 932; set vy1 437
    set h [expr {$vy1 - $vy0}]
    for {set k 0} {$k < 200} {incr k 5} {
        $c create rectangle $vx0 [expr {$vy0+$k}] $vx1 [expr {$vy0+$k+5}] -fill [mix #2b1d5c #ff8a5c [expr {$k/200.0}]] -outline ""
    }
    $c create oval 580 230 680 330 -fill #ffd27a -outline "" -tags vsun
    $c create oval 560 210 700 350 -outline #ffb86b -width 2 -tags vglow
    # Sea, drawn over the sun so it sets.
    for {set k 200} {$k < $h} {incr k 6} {
        $c create rectangle $vx0 [expr {$vy0+$k}] $vx1 [expr {min($vy1, $vy0+$k+6)}] -fill [mix #c75a5a #1a1440 [expr {($k-200)/double($h-200)}]] -outline ""
    }
    for {set i 0} {$i < 14} {incr i} {
        set yy [expr {$vy0 + 206 + $i * 9}]
        set w [expr {18 + $i * 5}]
        $c create line [expr {630-$w}] $yy [expr {630+$w}] $yy -fill #ffd27a -width 2 -tags [list glint glint$i]
    }
    $c create polygon $vx0 $vy1 $vx0 360 400 330 470 352 520 370 520 $vy1 -fill #120d26 -outline ""
    $c create polygon 760 $vy1 800 360 860 330 $vx1 300 $vx1 $vy1 -fill #0d0a1c -outline ""
    foreach {bx by} {450 170 470 160 490 175} { $c create line $bx $by [expr {$bx+6}] [expr {$by-4}] [expr {$bx+12}] $by -fill #2b1d3c -width 2 -tags bird }
    # Title overlay on the frame.
    $c create text 352 400 -anchor w -text "COASTLINE" -fill #ffffff -font {Helvetica 22 bold} -tags vtitle
    $c create text 354 422 -anchor w -text "a short film" -fill #ffe2c2 -font {Helvetica 10} -tags vtitle
    # Safe-area guides.
    $c create rectangle [expr {$vx0+30}] [expr {$vy0+17}] [expr {$vx1-30}] [expr {$vy1-17}] -outline #ffffff -dash {2 4}
    # Viewer controls.
    $c create text 320 452 -anchor w -text "00:00:12:04" -fill #f1f3f4 -font {Courier 13 bold} -tags tc
    set x 580
    foreach k {prev rew play next} {
        switch $k {
            play { rrect $c [expr {$x-14}] 442 [expr {$x+14}] 462 5 -fill #4fa3ff -outline ""; icon $c pause $x 452 #ffffff 0.6 }
            rew  { icon $c prev $x 452 #c9ccd1 0.7 }
            default { icon $c $k $x 452 #c9ccd1 0.7 }
        }
        incr x 36
    }
    rrect $c 760 447 900 457 4 -fill #26272c -outline ""
    $c create rectangle 762 449 762 455 -fill #6a6d75 -outline "" -tags scrub
    $c create text 938 452 -anchor e -text "100%" -fill #8a8e96 -font {Helvetica 8}
    # Inspector.
    rrect $c 956 70 1274 468 6 -fill #26272c -outline ""
    $c create text 968 86 -anchor w -text "DRONE_012" -fill #f1f3f4 -font {Helvetica 10 bold}
    $c create text 1262 86 -anchor e -text "Video  Audio  Effects" -fill #8a8e96 -font {Helvetica 8}
    $c create line 966 98 1264 98 -fill #36383f
    $c create text 968 112 -anchor w -text "Transform" -fill #c9ccd1 -font {Helvetica 9 bold}
    set y 132
    foreach {lbl v} {"Zoom" "1.120" "Position" "X 0.0   Y -24.0" "Rotation" "0.00" "Opacity" "100%"} {
        $c create text 976 $y -anchor w -text $lbl -fill #9aa0a6 -font {Helvetica 8}
        rrect $c 1050 [expr {$y-8}] 1180 [expr {$y+8}] 4 -fill #1c1d21 -outline ""
        $c create text 1058 $y -anchor w -text $v -fill #e8eaed -font {Courier 9} -tags [expr {$lbl eq "Zoom" ? "zoomv" : ""}]
        rrect $c 1188 [expr {$y-2}] 1258 [expr {$y+2}] 2 -fill #3a3c44 -outline ""
        $c create oval [expr {1220-5}] [expr {$y-5}] [expr {1220+5}] [expr {$y+5}] -fill #d6d9de -outline "" -tags [expr {$lbl eq "Zoom" ? "zoomk" : ""}]
        incr y 24
    }
    $c create line 966 [expr {$y-6}] 1264 [expr {$y-6}] -fill #36383f
    $c create text 968 [expr {$y+8}] -anchor w -text "Color  Primaries" -fill #c9ccd1 -font {Helvetica 9 bold}
    foreach lbl {Lift Gamma Gain} i {0 1 2} { video_wheel $c [expr {1008 + $i * 104}] [expr {$y+64}] 36 $lbl puck$i }
    set ::video_wy [expr {$y+64}]
    # Scope.
    set sy [expr {$y + 124}]
    rrect $c 966 $sy 1264 458 4 -fill #111215 -outline ""
    $c create text 972 [expr {$sy+8}] -anchor w -text "Waveform" -fill #6a6d75 -font {Helvetica 7 bold}
    set ::video_sy0 [expr {$sy+14}]
    for {set k 0} {$k < 48} {incr k} {
        set sx [expr {972 + $k * 6}]
        $c create line $sx 452 $sx 452 -fill #7fe0a0 -width 3 -tags sc$k
    }
    # Timeline.
    $c create rectangle 0 474 1280 720 -fill #17181b -outline ""
    $c create rectangle 0 474 1280 500 -fill #202125 -outline ""
    set x 14
    foreach t {Select Blade Trim Slip Snap Link} on {0 0 1 0 1 1} {
        rrect $c $x 479 [expr {$x+46}] 495 4 -fill [expr {$on ? "#3b4f6e" : "#2b2c31"}] -outline ""
        $c create text [expr {$x+23}] 487 -text $t -fill [expr {$on ? "#d8e8ff" : "#9aa0a6"}] -font {Helvetica 7 bold}
        incr x 50
    }
    $c create text 640 487 -text "Timeline 1   23.976 fps" -fill #8a8e96 -font {Helvetica 8 bold}
    $c create text 1266 487 -anchor e -text "00:00:12:04" -fill #ff5b5b -font {Courier 10 bold} -tags tc2
    # Ruler.
    $c create rectangle 150 500 1210 518 -fill #1c1d21 -outline ""
    for {set i 0} {$i <= 106} {incr i} {
        set rx [expr {150 + $i * 10}]
        if {$i % 10 == 0} {
            $c create line $rx 506 $rx 518 -fill #6a6d75
            $c create text [expr {$rx+3}] 506 -anchor w -text [format "00:00:%02d:00" [expr {10 + $i / 10}]] -fill #8a8e96 -font {Helvetica 6}
        } else {
            $c create line $rx [expr {$i % 5 == 0 ? 512 : 515}] $rx 518 -fill #4a4d55
        }
    }
    # Track headers and lanes.
    set tracks {
        {V3 #b277d9 {{380 230 "Title: COASTLINE"}}}
        {V2 #e07a5f {{170 260 "SUNSET_TL"} {600 300 "B_ROLL_03"}}}
        {V1 #4a90e2 {{150 220 "A001_C004"} {372 300 "DRONE_012"} {674 260 "A002_C001"} {936 270 "A003_C010"}}}
        {A1 #50c878 {{150 1060 "Score - Coastline.wav"}}}
        {A2 #2bb3a0 {{250 360 "VO_take2"} {700 400 "Ambience Sea"}}}
    }
    set y 522
    set ti 0
    foreach tr $tracks {
        lassign $tr name col clips
        set th [expr {$ti < 3 ? 34 : 38}]
        $c create rectangle 6 $y 146 [expr {$y+$th}] -fill #222328 -outline ""
        $c create rectangle 6 $y 9 [expr {$y+$th}] -fill $col -outline ""
        $c create text 18 [expr {$y+$th/2}] -anchor w -text $name -fill #e8eaed -font {Helvetica 9 bold}
        $c create text 44 [expr {$y+$th/2}] -anchor w -text [expr {$ti < 3 ? "Video [expr {3 - $ti}]" : "Audio [expr {$ti - 2}]"}] -fill #6a6d75 -font {Helvetica 7}
        foreach b {L M S} bx {92 108 124} on [list 0 0 [expr {$ti == 3}]] {
            rrect $c $bx [expr {$y+$th/2-7}] [expr {$bx+14}] [expr {$y+$th/2+7}] 3 -fill [expr {$on ? "#e5c07b" : "#2f3036"}] -outline ""
            $c create text [expr {$bx+7}] [expr {$y+$th/2}] -text $b -fill [expr {$on ? "#111" : "#9aa0a6"}] -font {Helvetica 7 bold}
        }
        $c create rectangle 150 $y 1210 [expr {$y+$th}] -fill [expr {$ti % 2 ? "#1d1e22" : "#1a1b1f"}] -outline ""
        set ci 0
        foreach cl $clips {
            lassign $cl x w label
            set x1 [expr {$x + $w - 2}]
            set trim [expr {$ti == 1 && $ci == 1}]
            set tag [expr {$trim ? "trim" : ""}]
            rrect $c $x [expr {$y+1}] $x1 [expr {$y+$th-1}] 4 -fill [mix $col #1a1b1f 0.25] -outline [mix $col #ffffff 0.3] -tags $tag
            if {$ti == 1 || $ti == 2} {
                # Filmstrip thumbnails.
                for {set tx [expr {$x+2}]} {$tx + 34 < $x1} {incr tx 36} {
                    video_thumb $c $tx [expr {$y+12}] 34 [expr {$th-14}] [expr {$tx / 37 + $ci}] [expr {$trim ? "trimthumb" : ""}]
                }
                if {$trim} { set ::video_trimy $y; set ::video_trimx $x }
            } elseif {$ti >= 3} {
                set pts {}
                for {set k [expr {$x+3}]} {$k < $x1 - 2} {incr k 3} {
                    set a [expr {(3 + 13 * abs(sin($k * 0.11)) * abs(cos($k * 0.023 + $ti))) * ($th / 40.0)}]
                    $c create line $k [expr {$y+$th/2+3-$a}] $k [expr {$y+$th/2+3+$a}] -fill [mix $col #ffffff 0.35]
                }
            }
            $c create rectangle [expr {$x+3}] [expr {$y+2}] [expr {$x+3+[font measure {Helvetica 7 bold} $label]+6}] [expr {$y+11}] -fill [mix $col #000000 0.35] -outline "" -tags $tag
            $c create text [expr {$x+6}] [expr {$y+6}] -anchor w -text $label -fill #ffffff -font {Helvetica 7 bold} -tags $tag
            incr ci
        }
        incr y [expr {$th + 2}]
        incr ti
    }
    # A cross dissolve on V1.
    rrect $c 556 556 600 576 3 -fill #ffffff -outline "" -stipple gray50
    $c create text 578 566 -text "X" -fill #1a1b1f -font {Helvetica 7 bold}
    # Trim handle and readout (V2, second clip, right edge).
    $c create rectangle 0 0 0 0 -fill #ffd34d -outline "" -tags thandle
    $c create rectangle 0 0 0 0 -fill #ffd34d -outline "" -tags tmask
    rrect $c 0 0 80 18 4 -fill #ffd34d -outline "" -tags tbox
    $c create text 0 0 -text "" -fill #111 -font {Courier 8 bold} -tags ttxt
    # Audio meters on the right.
    foreach k {0 1} {
        set mx [expr {1222 + $k * 18}]
        $c create rectangle $mx 522 [expr {$mx+12}] 712 -fill #111215 -outline ""
        vgrad $c $mx 522 [expr {$mx+12}] 712 #ff5b5b #50c878 6
        $c create rectangle $mx 522 [expr {$mx+12}] 712 -fill #111215 -outline "" -tags amc$k
    }
    # Playhead.
    $c create line 330 500 330 716 -fill #ff5b5b -width 2 -tags head
    $c create polygon 323 500 337 500 337 508 330 514 323 508 -fill #ff5b5b -outline "" -tags head
    set ::video_t0 [clock milliseconds]
    videoAnim $c
}

proc videoAnim {c} {
    # Time in seconds since the scene started.
    set t [expr {([clock milliseconds] - $::video_t0) / 1000.0}]
    set fr [expr {int($t * 24)}]
    # Playhead: 100 px per second of film, from 330.
    set hx [expr {330 + 100 * $t}]
    if {$hx > 1200} { set hx 1200 }
    $c coords head [expr {$hx}] 500 $hx 716
    set items [$c find withtag head]
    $c coords [lindex $items 1] [expr {$hx-7}] 500 [expr {$hx+7}] 500 [expr {$hx+7}] 508 $hx 514 [expr {$hx-7}] 508
    set tcx [format "00:00:%02d:%02d" [expr {12 + $fr / 24}] [expr {(4 + $fr) % 24}]]
    $c itemconfigure tc -text $tcx
    $c itemconfigure tc2 -text $tcx
    $c coords scrub 762 449 [expr {762 + min(136, 26 * $t)}] 455
    # Viewer: the sun sets, the glint shimmers, the birds drift.
    set sy [expr {230 + 22 * $t}]
    $c coords vsun 580 $sy 680 [expr {$sy+100}]
    $c coords vglow 560 [expr {$sy-20}] 700 [expr {$sy+120}]
    for {set i 0} {$i < 14} {incr i} {
        set w [expr {(18 + $i * 5) * (0.7 + 0.3 * sin($t * 5 + $i * 0.9))}]
        set yy [expr {302 + $i * 9}]
        $c coords glint$i [expr {630-$w}] $yy [expr {630+$w}] $yy
    }
    $c move bird 0.25 -0.03
    # Title fades in on the frame.
    set a [expr {min(1.0, $t / 1.5)}]
    $c itemconfigure vtitle -fill [mix #c75a5a #ffffff $a]
    # Trim: the right edge of B_ROLL_03 on V2 is dragged in, then out.
    set u [expr {$t < 0.8 ? 0.0 : ($t > 3.6 ? 1.0 : ($t - 0.8) / 2.8)}]
    set e [expr {0.5 - 0.5 * cos($u * 3.14159265 * 1.0)}]
    set ex [expr {898 - 150 * sin($e * 3.14159265 * 0.8)}]
    set y $::video_trimy
    set ty0 [expr {$y+1}]; set ty1 [expr {$y+33}]
    # The lane color covers the cut part of the clip.
    $c coords tmask [expr {$ex+1}] $ty0 899 $ty1
    $c itemconfigure tmask -fill #1d1e22
    $c coords thandle [expr {$ex-3}] [expr {$ty0-1}] [expr {$ex+2}] [expr {$ty1+1}]
    $c raise tmask trimthumb; $c raise thandle tmask
    set d [expr {int((898 - $ex) / 100.0 * 24)}]
    set active [expr {$u > 0.0 && $u < 1.0}]
    $c coords tbox [expr {$ex-40}] [expr {$ty0-20}] [expr {$ex+40}] [expr {$ty0-4}]
    $c coords ttxt $ex [expr {$ty0-12}]
    $c itemconfigure ttxt -text [format "-%02d:%02d" [expr {$d / 24}] [expr {$d % 24}]]
    $c itemconfigure tbox -state [expr {$active ? "normal" : "hidden"}]
    $c itemconfigure ttxt -state [expr {$active ? "normal" : "hidden"}]
    $c raise tbox; $c raise ttxt; $c raise head
    # Inspector: zoom keyframe, wheel pucks, and the scope.
    set z [expr {1.12 + 0.08 * sin($t * 1.2)}]
    $c itemconfigure zoomv -text [format "%.3f" $z]
    set kx [expr {1220 + 300 * ($z - 1.12)}]
    $c coords zoomk [expr {$kx-5}] 127 [expr {$kx+5}] 137
    for {set i 0} {$i < 3} {incr i} {
        set px [expr {1008 + $i * 104 + 9 * cos($t * 1.3 + $i * 2.1)}]
        set py [expr {$::video_wy + 9 * sin($t * 1.3 + $i * 2.1)}]
        $c coords puck$i [expr {$px-4}] [expr {$py-4}] [expr {$px+4}] [expr {$py+4}]
    }
    set top $::video_sy0
    for {set k 0} {$k < 48} {incr k} {
        set sx [expr {972 + $k * 6}]
        set lum [expr {0.35 + 0.35 * exp(-pow(($k - 24) / 6.0, 2)) * (1.0 - 0.15 * $t / 5.0) + 0.12 * sin($k * 0.7 + $t * 3)}]
        set h [expr {(452 - $top) * $lum}]
        $c coords sc$k $sx [expr {452 - $h}] $sx [expr {452 - $h * 0.4}]
    }
    # Audio meters.
    foreach k {0 1} {
        set lv [expr {0.55 + 0.3 * abs(sin($t * 7.3 + $k)) * abs(cos($t * 2.1))}]
        set mx [expr {1222 + $k * 18}]
        $c coords amc$k $mx 522 [expr {$mx+12}] [expr {712 - 190 * $lv}]
    }
    later 16 [list videoAnim $c]
}
