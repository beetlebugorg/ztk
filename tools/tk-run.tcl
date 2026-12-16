# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs each test file of a Tk source tree with a real `wish` and prints
# one line for each file: file, total, passed, skipped, failed.
# Use: xvfb-run -a tclsh tools/tk-run.tcl <tk source folder> <work folder> [log folder]
# It copies the tests to the work folder, because the tests write files.
# With a log folder, each file runs with `-verbose pse`, and its output
# goes to LOG/FILE.log, with "_" for "/" (tools/tksuite-bucket.tcl --wish).
# It needs wish, and timeout for the limit of 180 seconds of each file.
# The environment variable WISH names another wish, such as wish9.1.
# The tests of Tk 9 (a tests folder with main.tcl) load their own
# constraints, so the wrap gives them only -testdir, the folder of the
# file: the files of ttk/ find main.tcl in the folder above.

if {[llength $argv] < 2} {
    puts stderr "usage: tk-run.tcl SRC WORK \[LOGS\]"
    exit 2
}
lassign $argv src work logs
set wish [expr {[info exists env(WISH)] ? $env(WISH) : "wish"}]
set verbose ""
if {$logs ne ""} {
    file mkdir $logs
    set logs [file normalize $logs]
    set verbose " -verbose pse"
}
file mkdir $work
set work [file normalize $work]
exec cp -r [file join $src tests] [file join $work tests]
set ch [open [file join $work wrap.tcl] w]
if {[file exists [file join $src tests main.tcl]]} {
    set load {[list -testdir [file dirname [file normalize $f]]]}
} else {
    set load {[list -loadfile [file normalize constraints.tcl]]}
}
# Wish of Aqua on macOS loses its stdout and stderr: there the wrap puts
# them in the file of TKRUN_OUT, and the run reads it (ztk#1851). Tcl
# gives a closed standard channel to the next channel it opens. Wish of
# Windows has no console either, and there a new channel does not take
# the name stdout: tcltest writes to the file of TKRUN_OUT, and its
# errors to that file with .err after it.
puts -nonewline $ch [string map [list VERBOSE $verbose LOAD $load] {if {[tk windowingsystem] eq "aqua" && [info exists env(TKRUN_OUT)]} {
    close stdout
    open $env(TKRUN_OUT) w
    close stderr
    open $env(TKRUN_OUT) a
    fconfigure stdout -buffering line
    fconfigure stderr -buffering line
}
set f [lindex $argv 0]
set argv [concat LOADVERBOSE]
if {[tk windowingsystem] eq "win32" && [info exists env(TKRUN_OUT)]} {
    lappend argv -outfile $env(TKRUN_OUT) -errfile $env(TKRUN_OUT).err
}
set argc [llength $argv]
after 170000 {puts "WRAP-TIMEOUT"; exit 3}
if {[catch {source $f} m]} {puts "WRAP-ERROR $m"}
exit 0
}]
close $ch
cd [file join $work tests]
set files [lsort [glob -nocomplain *.test]]
lappend files {*}[lsort [glob -nocomplain ttk/*.test]]
set null [expr {$tcl_platform(platform) eq "windows" ? "NUL" : "/dev/null"}]
foreach f $files {
    set side [file join $work out.txt]
    file delete $side $side.err
    catch {exec env TKRUN_OUT=$side timeout -k 5 180 $wish [file join $work wrap.tcl] $f < $null 2>@1} out
    foreach part [list $side $side.err] {
        if {[file exists $part]} {
            set fd [open $part]
            append out \n [read $fd]
            close $fd
        }
    }
    set out [string trimright $out \n]
    if {$logs ne ""} {
        set log [open [file join $logs [string map {/ _} $f].log] w]
        puts $log $out
        close $log
    }
    set line ""
    foreach l [split $out \n] {
        if {[regexp {Total\s+[0-9]+} $l]} {set line $l}
    }
    if {$line eq ""} {
        puts "$f\tno summary"
    } else {
        set w [regexp -all -inline {\S+} $line]
        puts "$f\t[lindex $w 2]\t[lindex $w 4]\t[lindex $w 6]\t[lindex $w 8]"
    }
}
