# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# ztk film: a 60-second film of concept apps, each a ztk mock-up
# drawn live on a canvas, with a soundtrack made by ztcl::audio.
#
#     ztk --allow audio main.tcl
#
# lib/ holds the drawing helpers and the music; scenes/ holds one file
# per app, each a proc. The timeline at the end of this file says which
# scene plays when. To make your own film, edit the timeline.

set here [file dirname [file normalize [info script]]]
set ::offline 0
wm title . "ztk film"
wm geometry . 1280x720+40+40
if {[info exists env(FILM_T0)]} { wm attributes . -topmost 1 }
wm resizable . 0 0
. configure -background black
set W 1280; set H 720
source [file join $here lib draw.tcl]
source [file join $here lib music.tcl]
source [file join $here lib sfx.tcl]
source [file join $here lib mascot.tcl]
foreach f [lsort [glob [file join $here scenes *.tcl]]] { source $f }
if {[info exists env(FILM_SILENT)]} { ztcl::audio configure -device offline; set ::offline 1 } elseif {[catch {ztcl::audio configure -device default}]} { proc at {ms s} {} }
set ::now0 [clock milliseconds]
proc el {} { expr {[clock milliseconds] - $::now0} }
set ::gen 0
proc later {ms script} { after $ms [list if "\$::gen == $::gen" $script] }
if {[info exists env(FILM_T0)]} { set f [open $env(FILM_T0) w]; puts $f $::now0; close $f }
proc badge {} {
    destroy .badge
    label .badge -text "  Concept mock-up • built with ztk  " -background #1c1c1e -foreground #8e8e93 -font {Helvetica 9}
    place .badge -relx 1.0 -rely 1.0 -x -12 -y -12 -anchor se
}
# Each scene gets new widgets; the old ones stay on screen until the
# push that brings the new scene in is done.
set ::old {}
set ::cuts 0
set ::cur ""
proc clear {} {
    incr ::gen
    set ::old {}
    foreach w [winfo children .] { if {$w ne ".badge"} { lappend ::old $w } }
}
proc stage {bg} {
    clear
    set c .c$::gen
    canvas $c -width $::W -height $::H -background $bg -highlightthickness 0 -borderwidth 0
    place $c -x $::W -y 0
    set ::cur $c
    after idle badge
    return $c
}
# The push: the new scene slides in over DUR ms with an ease in and out,
# the old one drifts a third of the way and dims under it. DIR is left
# or up.
proc push {new dir {dur 420}} {
    set ::pushDur $dur
    set old $::old
    foreach w $old { if {[winfo exists $w]} { lower $w } }
    pushStep $new $old $dir [clock milliseconds]
    # A cameo on a few cuts: the lamplighter rides in on the leading
    # edge of the app, tips his flame up as it lands, and strolls off.
    if {$dur > 50 && [winfo exists $new] && [winfo class $new] eq "Canvas" && $::cuts in $::cameoCuts} {
        mascot $new pm
        pushMascot $new [clock milliseconds]
    }
}
set ::cameoCuts {2 4 6}
proc pushMascot {c t0} {
    if {![winfo exists $c]} return
    set e [expr {[clock milliseconds] - $t0}]
    set d $::pushDur
    if {$e > $d + 1500} { $c delete pm; return }
    # Riding in, then the lift on landing (a dip, then up), then the
    # pole comes down as he walks off to the left.
    set lift [expr {$e < $d ? 0.0 : $e < $d + 450 ? [seg $e $d [expr {$d + 450}]] : 1.0 - [seg $e [expr {$d + 450}] [expr {$d + 650}]]}]
    set w [ease [seg $e [expr {$d + 600}] [expr {$d + 1500}]]]
    set walk [expr {$e > $d + 600}]
    mascotAt $c pm [expr {70 - 190 * $w}] [expr {$::H - 26}] 4.6 [expr {$walk ? -1 : 1}] $walk $lift
    $c raise pm
    later 8 [list pushMascot $c $t0]
}
proc pushStep {new old dir t0} {
    set t [expr {min(1.0, ([clock milliseconds] - $t0) / double($::pushDur))}]
    set e [expr {$t < 0.5 ? 4*$t*$t*$t : 1 - pow(-2*$t + 2, 3)/2}]
    if {$dir eq "left"} {
        set nx [expr {int($::W * (1 - $e))}]; set ny 0
        set ox [expr {int(-$::W * 0.33 * $e)}]; set oy 0
    } else {
        set nx 0; set ny [expr {int($::H * (1 - $e))}]
        set ox 0; set oy [expr {int(-$::H * 0.33 * $e)}]
    }
    if {[winfo exists $new]} { place $new -x $nx -y $ny }
    foreach w $old { if {[winfo exists $w]} { place $w -x $ox -y $oy } }
    raise .badge
    if {$t < 1.0} {
        after 8 [list pushStep $new $old $dir $t0]
    } else {
        foreach w $old { destroy $w }
    }
}
# The opening: one small window on black, which grows to fill the frame.
proc intro {} {
    set c [stage black]
    place $c -x 0 -y 0
    set ::introT0 [clock milliseconds]; introAnim $c 0
}
proc ease {t} { expr {$t < 0.5 ? 4*$t*$t*$t : 1 - pow(-2*$t + 2, 3)/2} }
proc seg {n a b} { expr {max(0.0, min(1.0, ($n - $a) / double($b - $a)))} }
proc introAnim {c n} {
    set ms [expr {[clock milliseconds] - $::introT0}]
    if {$n == 0} {
        # The night sky and street of the game in strips, lit by his flame,
        # then the rings of the bloom, then him.
        set ::introItems {}
        for {set x 0} {$x < 1280} {incr x 20} {
            set bands {}
            for {set k 0} {$k < 20} {incr k} {
                set v [expr {$k / 19.0 * 3}]; set a [expr {min(2, int($v))}]
                lappend bands [expr {$k * 28}] [expr {($k + 1) * 28}] [mix [lindex {#080a1c #10142e #1a1d3e #262650} $a] [lindex {#10142e #1a1d3e #262650 #262650} $a] [expr {$v - $a}]]
            }
            lappend bands 560 570 #2e2c52 570 640 #0c0b1a 640 720 #0c0b1a
            foreach {ya yb base} $bands {
                set id [$c create rectangle $x $ya [expr {$x+20}] $yb -fill #000000 -outline ""]
                lappend ::introItems $id $base [expr {$x+10}] [expr {($ya+$yb)/2}]
            }
        }
        for {set k 0} {$k < 14} {incr k} { $c create oval 0 0 0 0 -width 0 -fill #000000 -tags [list bloom bloom$k] }
        mascot $c m
    }
    # 0-1400: he walks in out of the dark and settles at center.
    set w [expr {1 - pow(1 - [seg $ms 0 1400], 3)}]
    set mx [expr {-80 + 700 * $w}]
    # 1400-1900: he dips and lifts the pole high.
    set lift [seg $ms 1450 1950]
    mascotAt $c m $mx 560 6 1 [expr {$ms < 1300}] $lift
    lassign $::mascotFlame(m) fx fy
    # His flame lights the street around him; as he lifts it, it flares
    # and its reach grows until the warm light fills the frame.
    set flare [ease [seg $ms 1800 2350]]
    set R [expr {120 + 900 * $flare}]
    set a [expr {0.9 * [seg $ms 0 500] + 0.4 * $flare}]
    set ::finL [list $fx $fy $a $R]
    if {$ms < 2400} {
        foreach {id base x y} $::introItems { $c itemconfigure $id -fill [mix #000000 [finShade $base $x $y] [seg $ms 0 400]] }
        $c itemconfigure m -state normal
    }
    # 2150-2600: the light becomes the frame, then settles on the black
    # of the first app, on the downbeat.
    set g [ease [seg $ms 2100 2450]]
    set Rb [expr {1500.0 * $g}]
    set out [ease [seg $ms 2300 2600]]
    for {set k 0} {$k < 14} {incr k} {
        set f [expr {(14 - $k) / 14.0}]
        set r [expr {$Rb * $f}]
        $c coords bloom$k [expr {$fx-$r}] [expr {$fy-$r}] [expr {$fx+$r}] [expr {$fy+$r}]
        set warm [mix #d07a3a #fff0c8 [expr {pow(1 - $f, 1.5)}]]
        $c itemconfigure bloom$k -fill [mix $warm #07080a $out]
    }
    $c raise bloom
    if {$ms > 2350} { $c itemconfigure m -state hidden } else { $c raise m }
    if {$ms < 2620} { later 8 [list introAnim $c [incr n]] }
}
# Each scene: its start in ms, a color (unused by the push), its proc. The cuts
# come faster toward the end.
set ::timeline {
    0     ""      intro
    2600  #1ed760 sceneMusic
    8000  #ff9500 sceneStudio
    12800 #5856d6 sceneVideo
    17200 #c51a4a scenePi
    21400 #007aff sceneWrite
    25200 #af52de sceneDraw
    28800 #ff3b30 sceneMobile
    32000 #00c7be sceneDash
    35000 #30b0c7 sceneChat
    38000 #ffcc00 scenePhoto
    41000 #ff2d55 sceneFinale
}
# The beat grid of the music (sound/beat.tcl, made by sound/fetch.sh):
# every cut lands on a downbeat, the finale on the drop.
foreach f {beat.tcl envelope.tcl} {
    if {[file exists [file join $here sound $f]]} { source [file join $here sound $f] }
}
if {![info exists ::beat(bpm)]} { array set ::beat {bpm 120.0 t0 0 bar 2000 drop 41000} }
set ::beat(beatms) [expr {60000.0 / $::beat(bpm)}]
proc snap {ms} {
    if {$ms == 0} { return 0 }
    set n [expr {round(($ms - $::beat(t0)) / double($::beat(bar)))}]
    return [expr {int(round($::beat(t0) + $n * $::beat(bar)))}]
}
# Film time, and where it falls on the grid, for the scenes to animate
# from: beatPos returns beats since t0 (a float); beatEnv and beatBands
# the loudness and the 16 bands of the music now.
proc beatPos {} { expr {([el] - $::beat(t0)) / $::beat(beatms)} }
proc beatEnv {} {
    if {![info exists ::beat(env)]} { return 0.5 }
    set i [expr {max(0, int([el] * 60 / 1000))}]
    set v [lindex $::beat(env) $i]
    expr {$v eq "" ? 0.0 : $v}
}
proc beatBands {} {
    if {![info exists ::beat(bands)]} { return [lrepeat 16 0.5] }
    set i [expr {max(0, int([el] * 30 / 1000))}]
    set v [lindex $::beat(bands) $i]
    expr {$v eq "" ? [lrepeat 16 0.0] : $v}
}
set tl {}
foreach {ms col scene} $::timeline {
    set at [expr {$scene eq "sceneFinale" ? int($::beat(drop) - $::beat(bar)) : [snap $ms]}]
    lappend tl $at $col $scene
}
set ::timeline $tl
foreach {ms col scene} $::timeline {
    after $ms [list apply {{col scene} {
        $scene
        if {$col ne ""} {
            incr ::cuts
            if {$::cuts == 1} {
                push $::cur left 1
            } else {
                push $::cur [expr {$::cuts % 3 == 0 ? "up" : "left"}] [expr {420 - ($::cuts - 2) * 9}]
            }
        }
    }} $col $scene]
}
# The music: each bar is queued on the audio clock 4 s before it plays,
# so a busy frame never delays a note. (The engine holds a few thousand
# queued notes, so the whole film cannot be queued at once.)
if {[info procs musicStart] ne ""} {
    musicStart
} else {
    for {set n 0} {$n < 30} {incr n} {
        set t [expr {$n * 2000}]
        after [expr {max(0, $t - 4000)}] [list musicBar $n $t]
    }
    foreach d {0 120 240} m {57 64 69} { piano [expr {55500 + $d}] $m 3000 0.15 }
}
# The sounds of each app, queued 1 s before its scene.
foreach {ms col scene} $::timeline {
    if {$col ne ""} { after [expr {max(0, $ms - 1000)}] [list apply {{ms scene} { whoosh $ms; sceneSounds $scene $ms }} $ms $scene] }
}
after 60500 exit
