# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Makes the whole Ember guide in out/: ember.css, the pictures, the rules,
# the letter and poster PDFs, and the JSON. It stops at the first fail.
# Run: ztcl --allow file,channels,exec,clock,package,env --tclsh run.tcl ZTK [CHROMIUM]
# ZTK is a ztk program. CHROMIUM (default chromium) prints the PDFs.
set dir [file dirname [file normalize [info script]]]
set ztk [file normalize [lindex $argv 0]]
set chrome [expr {[llength $argv] > 1 ? [lindex $argv 1] : "chromium"}]
set ztcl [info nameofexecutable]
# An old ztcl program gives no path: take ZTCL, else ztcl on the PATH.
if {$ztcl eq ""} {set ztcl [expr {[info exists env(ZTCL)] ? $env(ZTCL) : "ztcl"}]}
set out [file join $dir out]
file mkdir $out
proc step {name args} {
    puts "guide: $name"
    flush stdout
    if {[catch {exec {*}$args >@ stdout 2>@ stderr} msg opts]} {
        puts stderr "guide: $name failed ([dict get $opts -errorcode]): $msg"
        exit 1
    }
}
step theme $ztcl --allow file,channels --tclsh [file join $dir theme.tcl]
# The commands of Tcl, so that the coverage rule finds only widgets.
set f [open [file join $out tcl-commands.txt] w]
puts $f [join [lsort [info commands]] \n]; close $f
set env(ZTK_POPUPS) 0
step pictures $ztk --headless --scale 3 [file join $dir shots.tcl] $out
step cover $ztk --headless --scale 3 [file join $dir hero.tcl] $dir
step rules $ztcl --allow file,channels --tclsh [file join $dir check.tcl]
step pdf $ztcl --allow file,channels,exec,clock,package --tclsh [file join $dir build.tcl] $out $chrome $ztk
step json $ztcl --allow file,channels --tclsh [file join $dir export.tcl]
puts "guide: done, $out"
