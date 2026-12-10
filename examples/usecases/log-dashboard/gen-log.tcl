# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! gen-log: writes the lines of a fake service log, for the dashboard.
#! Each line is: TIME LEVEL SERVICE MESSAGE, with TIME in ISO 8601 form.
#! The levels and the services come from the random source of Tcl with a
#! fixed seed, so two runs write the same lines.
#!
#!   ztk --headless --root DIR gen-log.tcl FILE ?-burst N? ?-rate N?
#!
#! -burst N writes N lines at once, one second of log time for each 20
#! lines, from 2026-11-28T09:00:00, and ends. Without it, the script
#! appends -rate lines each second (default 20) with the time of the
#! clock, until a kill.

lassign $argv file
set burst 0
set rate 20
if {[set i [lsearch $argv -burst]] >= 0} { set burst [lindex $argv $i+1] }
if {[set i [lsearch $argv -rate]] >= 0} { set rate [lindex $argv $i+1] }
expr {srand(42)}

set services {api auth db cache worker}
set msgs {
    INFO  {"GET /items 200" "user signed in" "job done" "cache hit" "POST /orders 201"}
    DEBUG {"pool size 8" "retry in 50 ms" "plan cached"}
    WARN  {"slow query 812 ms" "retry 2 of 3" "queue depth 900"}
    ERROR {"GET /items 500" "connection reset" "timeout after 5 s"}
}

proc pick {l} { lindex $l [expr {int(rand() * [llength $l])}] }

# One line. The weights of the levels change with the minute of the
# second of log time, so the chart shows a burst of errors.
proc line {t} {
    set r [expr {rand()}]
    set storm [expr {($t / 20) % 6 == 4}]
    if {$r < ($storm ? 0.30 : 0.04)} {
        set lv ERROR
    } elseif {$r < ($storm ? 0.45 : 0.14)} {
        set lv WARN
    } elseif {$r < 0.30} {
        set lv DEBUG
    } else {
        set lv INFO
    }
    return [format "%s %-5s %-6s %s" [clock format $t -format %Y-%m-%dT%H:%M:%S -gmt 1] $lv [pick $::services] [pick [dict get $::msgs $lv]]]
}

set f [open $file a]
if {$burst > 0} {
    set t0 [clock scan 2026-11-28T09:00:00 -format %Y-%m-%dT%H:%M:%S -gmt 1]
    for {set i 0} {$i < $burst} {incr i} { puts $f [line [expr {$t0 + $i / 20}]] }
    close $f
    return
}
fconfigure $f -buffering line
proc tick {} {
    set t [clock seconds]
    for {set i 0} {$i < $::rate} {incr i} { puts $::f [line $t] }
    after 1000 tick
}
tick
vwait forever
