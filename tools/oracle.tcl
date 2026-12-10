# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs a script in wish 8.6.16 and in ztk, and prints the difference.
# Use: tclsh tools/oracle.tcl script.tcl [args...]
# Build the ztk side first: zig build
# It needs wish, xvfb-run, diff, and systemd-run.
# Exit status: 0 equal, 1 different, 77 when wish or xvfb-run is missing.

set root [file dirname [file dirname [file normalize [info script]]]]
if {![llength $argv]} {
    puts stderr "usage: oracle.tcl script.tcl \[args...\]"
    exit 2
}
set script [lindex $argv 0]
set rest [lrange $argv 1 end]
foreach tool {wish xvfb-run} {
    if {[auto_execok $tool] eq ""} {
        puts "SKIP: $tool is not on the path"
        exit 77
    }
}
set runner [file join $root zig-out bin ztk]
if {![file executable $runner]} {
    puts "SKIP: build ztk first: zig build"
    exit 77
}
set work [file join /tmp oracle.[pid].[expr {int(rand() * 1000000)}]]
file mkdir $work
set cap {systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 --}
catch {exec {*}$cap xvfb-run -a wish $script {*}$rest > $work/wish.txt 2> $work/wish.err}
catch {exec {*}$cap $runner --headless $script {*}$rest > $work/ztk.txt 2> $work/ztk.err}

proc slurp {path} {
    set ch [open $path rb]
    set data [read $ch]
    close $ch
    return $data
}
# The first lines of a file, as `head -N` shows them.
proc head {path n} {
    set lines [split [slurp $path] \n]
    if {[lindex $lines end] eq ""} {set lines [lrange $lines 0 end-1]}
    return [join [lrange $lines 0 [expr {$n - 1}]] \n]
}

# Prints text, with no empty line for no text.
proc show {text} {
    if {$text ne ""} {puts $text}
}

set rc 1
if {[catch {exec diff -u $work/wish.txt $work/ztk.txt > $work/diff.txt}] == 0} {
    puts "equal: [regexp -all \n [slurp $work/wish.txt]] lines"
    set rc 0
} else {
    show [head $work/diff.txt 60]
    puts "wish errors:"
    show [head $work/wish.err 5]
    puts "ztk errors:"
    show [head $work/ztk.err 5]
}
file delete -force $work
exit $rc
