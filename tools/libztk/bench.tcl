# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs start.py and widgets.py 5 times each in a private Xvfb, on libztk
# or, with the argument "tk", on the Tk of the system. Prints each time
# and the largest resident set. docs/python-tkinter.md has the medians.
# The two scripts are in tests/libztk.
# Use: tclsh tools/libztk/bench.tcl LIBDIR|tk
# It needs xvfb-run, python3, and env.
# Exit status: 77 when xvfb-run is missing.

set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set here [file join $root tests libztk]
if {[auto_execok xvfb-run] eq ""} {
    puts "SKIP: xvfb-run is not on the path"
    exit 77
}
if {[llength $argv] != 1} {
    puts stderr "usage: bench.tcl LIBDIR|tk"
    exit 2
}
# The runs are one program for xvfb-run: each script runs 5 times.
set cmd {}
foreach {script flag} {start.py {} widgets.py --exit} {
    for {set i 0} {$i < 5} {incr i} {
        lappend cmd [list python3 -I [file join $here $script] {*}$flag]
    }
}
set tmp [file join /tmp ztkbench.[pid]]
file mkdir $tmp
set sh [open [file join $tmp runs.tcl] w]
puts $sh "set rc 0\nforeach c [list $cmd] {\n    if {\[catch {exec {*}\$c 2>@1} out\]} {puts stderr \$out} else {puts \$out}\n}"
close $sh
set env_ [list env -u WAYLAND_DISPLAY]
if {[lindex $argv 0] ne "tk"} {lappend env_ LD_LIBRARY_PATH=[lindex $argv 0]}
catch {exec {*}$env_ xvfb-run -a [info nameofexecutable] [file join $tmp runs.tcl] 2>@1} out
puts $out
file delete -force $tmp
