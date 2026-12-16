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
foreach f [lsort [glob [file join $here scenes *.tcl]]] { source $f }
if {[info exists env(FILM_SILENT)]} { ztcl::audio configure -device offline; set ::offline 1 } elseif {[catch {ztcl::audio configure -device default}]} { proc at {ms s} {} }
set ::now0 [clock milliseconds]
proc el {} { expr {[clock milliseconds] - $::now0} }
set ::gen 0
proc later {ms script} { after $ms [list if "\$::gen == $::gen" $script] }
if {[info exists env(FILM_T0)]} { set f [open $env(FILM_T0) w]; puts $f $::now0; close $f }
proc badge {} {
    destroy .badge
    label .badge -text "  Concept mock-up • built with ztk  " -background #000000 -foreground #ffffff -font {Helvetica 10 bold}
    place .badge -relx 1.0 -rely 1.0 -x -12 -y -12 -anchor se
}
proc clear {} {
    incr ::gen
    foreach w [winfo children .] { if {$w ne ".card" && $w ne ".badge"} { destroy $w } }
}
proc stage {bg} {
    clear
    canvas .c -width $::W -height $::H -background $bg -highlightthickness 0 -borderwidth 0
    place .c -x 0 -y 0
    after idle badge
    return .c
}
# The wipe: a bar of color sweeps across in 280 ms, and the next scene
# is underneath it. Nothing stops.
proc wipe {color} {
    destroy .card
    canvas .card -width 160 -height $::H -background $color -highlightthickness 0
    place .card -x -160 -y 0
    wipeStep 0
}
proc wipeStep {i} {
    if {![winfo exists .card]} return
    if {$i > 14} { destroy .card; return }
    place .card -x [expr {int(-160 + ($::W + 320) * $i / 14.0)}] -y 0
    raise .card
    after 20 [list wipeStep [incr i]]
}

# --- The timeline ------------------------------------------------------
# The opening: one small window on black, which grows to fill the frame.
proc intro {} {
    set c [stage black]
    introAnim $c 0
}
proc introAnim {c n} {
    $c delete all
    set t [expr {min(1.0, $n / 120.0)}]
    set e [expr {$t < 0.5 ? 4*$t*$t*$t : 1 - pow(-2*$t + 2, 3)/2}]
    set w [expr {120 + (1280 - 120) * $e}]; set h [expr {80 + (720 - 80) * $e}]
    set x0 [expr {640 - $w/2}]; set y0 [expr {360 - $h/2}]
    set g [expr {int(30 + 220 * min(1.0, $n / 30.0))}]
    rrect $c $x0 $y0 [expr {$x0+$w}] [expr {$y0+$h}] [expr {12 * (1-$e)}] -fill [hex [expr {$g*0.07}] [expr {$g*0.07}] [expr {$g*0.08}]] -outline [hex $g $g $g] -width 1
    $c create rectangle $x0 $y0 [expr {$x0+$w}] [expr {$y0+max(8,24*(1-$e))}] -fill [hex [expr {$g*0.15}] [expr {$g*0.15}] [expr {$g*0.17}]] -outline ""
    foreach i {0 1 2} col {#ff5f57 #febc2e #28c840} { $c create oval [expr {$x0+8+$i*14}] [expr {$y0+6}] [expr {$x0+18+$i*14}] [expr {$y0+16}] -fill $col -outline "" }
    # A pulse of light inside the window, as if an app is about to open.
    set r [expr {20 + 200 * $e}]
    for {set k 6} {$k > 0} {incr k -1} {
        set rr [expr {$r * $k / 6.0}]
        $c create oval [expr {640-$rr}] [expr {360-$rr}] [expr {640+$rr}] [expr {360+$rr}] -fill [hsv [expr {0.6 + $n*0.004 + $k*0.03}] 0.7 [expr {0.15 + 0.12*(6-$k)*$e}]] -outline ""
    }
    later 16 [list introAnim $c [incr n]]
}
# Each scene: its start in ms, the color of its wipe, its proc. The cuts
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
foreach {ms col scene} $::timeline {
    after $ms [list apply {{col scene} {
        $scene
        if {$col ne ""} { wipe $col }
    }} $col $scene]
}
after 55500 sceneEnd
after 60500 exit
# The music: each bar is queued on the audio clock 4 s before it plays,
# so a busy frame never delays a note. (The engine holds a few thousand
# queued notes, so the whole film cannot be queued at once.)
for {set n 0} {$n < 30} {incr n} {
    set t [expr {$n * 2000}]
    after [expr {max(0, $t - 4000)}] [list musicBar $n $t]
}
foreach d {0 120 240} m {57 64 69} { piano [expr {55500 + $d}] $m 3000 0.15 }
foreach {ms col scene} $::timeline { if {$col ne ""} { whoosh $ms } }
after 60500 exit
