# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Times a resize of a real window with flex and with grid. It runs ztk
# with the X11 client on a private Xvfb server, makes the window of
# bench/flex-resize.tcl with N widgets, and gives the window a new size
# for each of 300 frames. It prints the frame time of each mode and size
# (p50, p99, max, from `clock microseconds` around `update`), and the
# layout stage of ZTK_FRAME_STATS (p50, p99). The frame includes the CPU
# draw and the copy to the X server.
# FRAMES sets the count of frames.
# Use: tclsh tools/flex-resize.tcl [ztk] [N ...]     (build with -Doptimize=ReleaseFast)
# It needs Xvfb, env, and timeout.
# Exit status: 77 when Xvfb is missing.

set root [file dirname [file dirname [file normalize [info script]]]]
set ztk [file join $root zig-out bin ztk]
if {[llength $argv] > 0 && [lindex $argv 0] ne ""} {set ztk [lindex $argv 0]}
set sizes [lrange $argv 1 end]
if {![llength $sizes]} {set sizes {100 1000 5000}}
if {[auto_execok Xvfb] eq ""} {
    puts "SKIP: no Xvfb"
    exit 77
}
set frames 300
if {[info exists env(FRAMES)] && $env(FRAMES) ne ""} {set frames $env(FRAMES)}

proc slurp {path} {
    set ch [open $path rb]
    set data [read $ch]
    close $ch
    return $data
}

set tmp [file join /tmp ztkfr.[pid].[expr {int(rand() * 1000000)}]]
file mkdir $tmp
file attributes $tmp -permissions 0700
set n 97
while {[file exists /tmp/.X11-unix/X$n]} {incr n}
set xpid [exec Xvfb :$n -screen 0 1280x1024x24 -nolisten tcp > $tmp/xvfb.log 2>@1 &]
proc cleanup {} {
    global xpid tmp
    catch {exec kill $xpid}
    file delete -force $tmp
}
set i 0
while {![file exists /tmp/.X11-unix/X$n] && $i < 50} {after 100; incr i}

set ch [open $tmp/run.tcl w]
puts -nonewline $ch {lassign $argv bench mode n frames
source $bench
flexBench $mode $n
wm geometry . 1000x700
update
set times {}
for {set i 0} {$i < $frames} {incr i} {
    set t0 [clock microseconds]
    wm geometry . [expr {900 + ($i % 60) * 5}]x[expr {650 + ($i % 40) * 4}]
    update
    lappend times [expr {[clock microseconds] - $t0}]
}
set times [lsort -integer $times]
proc ms {us} { format %.3f [expr {$us / 1000.0}] }
set k [llength $times]
puts "frame ms p50 [ms [lindex $times [expr {$k / 2}]]] p99 [ms [lindex $times [expr {$k * 99 / 100}]]] max [ms [lindex $times end]]"
destroy .
}
close $ch

foreach size $sizes {
    foreach mode {flex grid} {
        catch {exec env -u WAYLAND_DISPLAY DISPLAY=:$n XAUTHORITY=$tmp/none ZTK_FRAME_STATS=1 \
            timeout 300 $ztk $tmp/run.tcl [file join $root bench flex-resize.tcl] $mode $size $frames \
            > $tmp/out 2> $tmp/err}
        set frame {}
        foreach l [split [slurp $tmp/out] \n] {
            if {[string match "frame ms*" $l]} {lappend frame $l}
        }
        if {![llength $frame]} {
            set err [slurp $tmp/err]
            set frame [list "no result: [string range $err end-299 end]"]
        }
        set layout {}
        foreach l [split [slurp $tmp/err] \n] {
            if {[regexp {^layout: count [0-9]*, p50 ([0-9]*) us, p99 ([0-9]*) us.*} $l -> a b]} {
                lappend layout "layout us p50 $a p99 $b"
            }
        }
        puts "x11 $mode-$size: [string trimright [join $frame \n] \n]; [join $layout \n]"
    }
}
cleanup
