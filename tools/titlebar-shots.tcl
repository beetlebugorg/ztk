# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Takes the pictures of the samples of the title bar on macOS: each
# script of examples/titlebar/ in light and dark, as the window that ztk
# shows, with its shadow, into docs/site/shots/macos-titlebar-NAME-SCHEME.png.
# The name mail is examples/titlebar.tcl, the picture at the top of the
# page, as macos-titlebar-SCHEME.png.
# Each picture is a real capture of the window (screencapture -l).
# Run: ztcl --allow file,channels,exec,event,clock --tclsh tools/titlebar-shots.tcl ?NAME ...?
set root [file dirname [file dirname [file normalize [info script]]]]
set ztk [file join $root zig-out bin ztk]
set names $argv
if {![llength $names]} { set names {mail toolbar tall sidebar} }
set tmp [file join $root zig-out titlebar-shots]
file mkdir $tmp

# The id of the window of the process PID, from CoreGraphics.
proc windowOf {pid} {
    global root
    for {set i 0} {$i < 40} {incr i} {
        catch {exec swift [file join $root tools macos window-id.swift] -pid $pid} id
        if {[string is integer -strict $id]} { return $id }
        after 250
    }
    error "no window of process $pid"
}

foreach name $names {
    foreach scheme {light dark} {
        set run [file join $tmp run-$name-$scheme.tcl]
        set f [open $run w]
        puts $f "ztk::style scheme $scheme"
        set script [expr {$name eq "mail" ? [file join $root examples titlebar.tcl] : [file join $root examples titlebar $name.tcl]}]
        puts $f [list source $script]
        puts $f "after 300 {raise .; focus -force .}"
        close $f
        set pid [exec $ztk $run &]
        set id [windowOf $pid]
        after 1500
        set out [file join $root docs site shots [expr {$name eq "mail" ? "macos-titlebar-$scheme.png" : "macos-titlebar-$name-$scheme.png"}]]
        exec screencapture -x -l $id $out
        exec kill $pid
        puts "$out"
    }
}
