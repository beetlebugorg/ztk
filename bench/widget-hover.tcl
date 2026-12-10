# The time of a frame with one change in a full window
# (docs/dev/widget-recording.md): examples/gallery.tcl, then 200 frames
# of a hover that comes onto the button Save and leaves it ("hover"), or
# 200 frames of a scroll of the text of the gallery by one line
# ("scroll"). Each other widget replays its picture when the recording
# is on.
# Use: ZTK_FRAME_STATS=1 ztk --headless bench/widget-hover.tcl hover|scroll
# ZTK_RECORD=0 paints each widget each frame. The line "paint:" of the
# stats at the end compares the two; the time of `update` is the pace of
# the frames, so the script does not print it.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set phase [expr {[llength $argv] ? [lindex $argv 0] : "hover"}]
set ex [file join [file dirname [file normalize [info script]]] .. examples]
# `ztk::style load` reads from the folder of the main script, bench/:
# the sheet of the gallery comes in through `ztk::style add`.
rename ::ztk::style ::ztk::style_base
proc ::ztk::style {sub args} {
    if {$sub ne "load"} { return [::ztk::style_base $sub {*}$args] }
    set f [open [file join $::ex [lindex $args 0]]]
    set css [read $f]
    close $f
    return [::ztk::style_base add $css]
}
source [file join $ex gallery.tcl]
wm geometry . 1000x1000
for {set i 1} {$i <= 200} {incr i} {
    $tx.t insert end "\nLine $i of the notes, long enough to wrap in the text of the gallery."
}
update
if {$phase eq "hover"} {
    set x [expr {[winfo rootx $b.save] - [winfo rootx .] + [winfo width $b.save] / 2}]
    set y [expr {[winfo rooty $b.save] - [winfo rooty .] + [winfo height $b.save] / 2}]
    for {set k 0} {$k < 200} {incr k} {
        if {$k % 2} { ztk::inject . motion 4 4 } else { ztk::inject . motion $x $y }
        update
    }
} else {
    for {set k 0} {$k < 200} {incr k} {
        $tx.t yview scroll 1 units
        update
    }
}
puts "$phase: 200 frames"
