# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The sounds of the apps: each scene has a list of cues, an offset in ms
# from the start of the scene and a kind of sound. main.tcl and
# soundtrack.tcl both play them from here, so the film and its rendered
# soundtrack hear the same thing. Needs lib/music.tcl.

# The samples, in sound/ (see sound/sources.txt): each file is loaded
# once per gain and kept. Repeats vary the gain a little, by a fixed
# sequence, so the film and the soundtrack hear the same mix.
set ::sfxDir [file join [file dirname [file dirname [file normalize [info script]]]] sound]
array set ::samples {}
set ::sfxN 0
set ::sfxVary {1.0 0.86 0.95 0.80 0.91 1.0 0.84 0.93}
proc sample {name gain} {
    set gain [expr {round($gain * 100) / 100.0}]
    set k "$name $gain"
    if {![info exists ::samples($k)]} {
        set f [file join $::sfxDir sfx-$name.wav]
        if {![file exists $f]} { return "" }
        set ::samples($k) [ztcl::audio load $f -gain $gain]
    }
    return $::samples($k)
}
# Plays sample NAME at T ms, at GAIN times a little variation.
proc hit {name t gain} {
    set v [lindex $::sfxVary [expr {[incr ::sfxN] % [llength $::sfxVary]}]]
    set s [sample $name [expr {$gain * $v}]]
    if {$s ne ""} { at $t $s }
}
# The drums, bass, lead and song of the studio and music app are in the
# music track: their pictures follow its beat grid, so they play nothing.
proc sfx {kind t} {
    switch $kind {
        click   { hit click $t 0.55 }
        tap     { hit click $t 0.40 }
        tick    { hit click $t 0.22 }
        key     { hit key $t 0.22 }
        pop     { hit chime $t 0.40 }
        send    { hit chime $t 0.45 }
        recv    { hit chime $t 0.30 }
        ding    { hit ding $t 0.50 }
        shutter { hit shutter $t 0.60 }
        swell   { hit impact $t 0.85 }
        kick - snare - hat - bass - lead - song {}
    }
}
# The scene changes: the whoosh sample, in place of music.tcl's tones.
proc whoosh {t} { hit whoosh $t 0.30 }

# The studio's sequencer plays its pattern: 16 steps of 125 ms.
proc studioCues {} {
    set rows {kick snare hat bass lead}
    set pat {
        {1 0 0 0 1 0 0 0 1 0 0 0 1 0 0 0}
        {0 0 0 0 1 0 0 0 0 0 0 0 1 0 0 0}
        {1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1}
        {1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 1}
        {1 0 0 1 0 0 1 0 1 0 0 1 0 1 0 0}
    }
    set out {}
    for {set s 0} {$s < 36} {incr s} {
        foreach r $rows p $pat { if {[lindex $p [expr {$s % 16}]]} { lappend out [expr {$s*125}] $r } }
    }
    return $out
}
proc typeCues {from n gap} { set out {}; for {set i 0} {$i < $n} {incr i} { lappend out [expr {$from + $i*$gap}] key }; return $out }

set ::cues [dict create \
    sceneMusic  {200 click 400 song 4400 click} \
    sceneStudio [studioCues] \
    sceneVideo  {300 click 900 tick 1200 tick 1500 tick 1800 tick 2100 tick 2400 tick 2700 click 3200 tick 3500 tick} \
    scenePi     {396 tap 858 tap 1320 tap 1782 tap 2400 ding} \
    sceneWrite  [concat {200 click} [typeCues 400 52 60] {3600 click}] \
    sceneDraw   {0 pop 600 pop 1200 pop 1800 tick 2400 pop 3000 click} \
    sceneMobile {200 tap 1400 ding 2600 tap} \
    sceneDash   {200 click 1300 ding 2200 tick 2500 tick} \
    sceneChat   {0 recv 620 send 1240 recv 1860 send 2480 recv 2860 send} \
    scenePhoto  {100 shutter 900 tick 1300 tick 1700 tick 2100 tick 2500 tick} \
    sceneFinale {0 swell 2000 kick 4000 kick 6000 kick} \
]
# Plays the cues of SCENE, which starts at T ms.
proc sceneSounds {scene t} {
    if {![dict exists $::cues $scene]} return
    foreach {d kind} [dict get $::cues $scene] { sfx $kind [expr {$t + $d}] }
}
