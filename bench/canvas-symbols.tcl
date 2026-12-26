# Pan and zoom a field of editable symbols. Use the same script on both
# revisions. Run the timing loop in a window or with --headless. A window
# measures how long update keeps the caller busy, including any wait for
# the renderer. A GPU trace measures the work on the device.
# Usage: ztk bench/canvas-symbols.tcl ?live? ?packed? ?small? ?jumps?
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set live [expr {"live" in $argv}]
set packed [expr {"packed" in $argv}]
wm title . "Repeated canvas symbols"
wm geometry . [expr {"small" in $argv ? "360x670" : "960x640"}]
canvas .c -width 960 -height 640 -highlightthickness 0 -background #dceff7 \
    -scrollregion {0 0 1776 1152} -xscrollincrement 1 -yscrollincrement 1
pack .c -fill both -expand 1
proc mark {c x y tag} {
    set m [list 1 0 0 1 $x $y]
    $c create path {M0 -9 L7 4 L-7 4 Z} -fill #bb3048 -outline #1c3843 \
        -width 1 -tags [list cap $tag] -transform $m
    $c create path {M-8 7 Q-4 4 0 7 T8 7} -outline #1c3843 \
        -width 1.5 -tags [list base $tag] -transform $m
}
if {$packed} {
    canvas .src
    mark .src 0 0 buoy
    set mark [.src bulk pack]
    destroy .src
}
set start [clock microseconds]
for {set j 0} {$j < 48} {incr j} {
    for {set i 0} {$i < 74} {incr i} {
        set x [expr {12 + 24*$i}]
        set y [expr {12 + 24*$j}]
        if {$packed} {
            .c bulk import $mark -at [list $x $y] -tags m$i-$j
        } else {
            mark .c $x $y m$i-$j
        }
    }
}
puts [format "%d items created in %.2f ms" [llength [.c find all]] \
    [expr {([clock microseconds] - $start)/1000.0}]]
if {[llength [.c find withtag m30-20]] != 2} {error "lost group"}
update
proc frame {name} {
    set t [clock microseconds]
    update
    lappend ::sample($name) [expr {[clock microseconds] - $t}]
    if {$::live} {after 16}
}
proc tour {} {
    catch {unset ::sample}
    for {set k 0} {$k < 120} {incr k} {
        set d [expr {$k < 60 ? 1 : -1}]
        .c xview scroll [expr {5*$d}] units
        .c yview scroll [expr {3*$d}] units
        frame pan
    }
    for {set k 0} {$k < 40} {incr k} {
        .c view zoom [expr {$k < 20 ? 1.025 : 1.0/1.025}] 480 320
        frame zoom
    }
    for {set k 0} {$k < 8} {incr k} {
        .c itemconfigure cap -fill [expr {$k % 2 ? "#bb3048" : "#007c68"}]
        frame color
    }
    foreach name {pan zoom color} {
        report $name $::sample($name)
    }
}
# Long pans cross the retained region. Report outliers separately.
proc jumps {} {
    foreach z {1.0 1.3 1.6 2.0 3.0} {
        set t [clock microseconds]
        .c view zoom [expr {$z/[.c view zoom]}] 180 320
        update
        puts [format "zoom %3.1f  first %7.2f ms" $z [expr {([clock microseconds]-$t)/1000.0}]]
        foreach {dx dy n} {5 3 60 40 60 20} {
            set ::sample(jump) {}
            for {set i 0} {$i < $n} {incr i} {
                set d [expr {$i < $n/2 ? 1 : -1}]
                .c xview scroll [expr {$d*$dx}] units
                .c yview scroll [expr {$d*$dy}] units
                frame jump
            }
            report "pan $dx $dy" $::sample(jump)
        }
        if {$z != 1.0} {.c view zoom [expr {1.0/[.c view zoom]}] 180 320}
        update
    }
}
proc report {name times} {
    set us [lsort -integer $times]
    set n [llength $us]
    set slow 0
    foreach elapsed $us {if {$elapsed>60000} {incr slow}}
    puts [format "%-10s %3d frames  median %7.2f ms  p95 %7.2f ms  max %7.2f ms  over 60 ms %d" \
        $name $n [expr {[lindex $us [expr {$n/2}]]/1000.0}] \
        [expr {[lindex $us [expr {int(ceil($n*0.95))-1}]]/1000.0}] \
        [expr {[lindex $us end]/1000.0}] $slow]
    flush stdout
}
tour
if {"jumps" in $argv} {jumps}
if {$live} {
    bind . <space> {tour}
    bind . <Escape> {exit}
    puts "Press Space to repeat the tour or Escape to close."
} else {
    exit
}
