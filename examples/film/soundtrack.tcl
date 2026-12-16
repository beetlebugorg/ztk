# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Renders the soundtrack of the film to a WAV file, with no sound
# device: ztcl::audio's offline device mixes every note at its frame.
#
#     ztk --headless --allow audio soundtrack.tcl out.wav ?OFFSET-MS?
#
# OFFSET-MS moves every sound later (or earlier, when negative), to line
# the music up with a screen recording.

set here [file dirname [file normalize [info script]]]
set ::offline 1
source [file join $here lib music.tcl]
source [file join $here lib sfx.tcl]
ztcl::audio configure -device offline
lassign $argv out off
if {$off eq ""} { set off 0 }
rename at at0
proc at {ms s} {
    set f [expr {int(($ms + $::off) * 48)}]
    if {$f >= 0} { ztcl::audio play $s -at $f }
}
set ::off $off
# The same events as the timeline of main.tcl.
for {set n 0} {$n < 30} {incr n} { musicBar $n [expr {$n * 2000}] }
# The timeline of main.tcl, read from it.
set src [read [set ch [open [file join $here main.tcl]]]][close $ch]
regexp {set ::timeline \{([^\}]*)\}} $src -> tl
foreach {ms col scene} $tl { if {$col ne ""} { whoosh $ms; sceneSounds $scene $ms } }
foreach d {0 120 240} m {57 64 69} { piano [expr {55500 + $d}] $m 3000 0.15 }
set pcm [ztcl::audio render 61000 -format s16]
set n [string length $pcm]
set f [open $out wb]
puts -nonewline $f [binary format a4ia4a4issiissa4i RIFF [expr {36 + $n}] WAVE "fmt " 16 1 2 48000 192000 4 16 data $n]
puts -nonewline $f $pcm
close $f
exit
