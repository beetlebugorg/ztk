# The time of one scroll step of a text widget (ztk#2321): MB megabytes of
# lines of 70 characters with -wrap word, moved by yview scroll 3 units,
# 200 times. Use: ztk --headless bench/text-scroll.tcl ?MB?
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set mb [expr {$argc > 0 ? [lindex $argv 0] : 10}]
wm geometry . 800x600
text .t -wrap word
pack .t -fill both -expand 1
set line "[string repeat {lorem ipsum } 5]dolor sit amet\n"
set n [expr {$mb * 1000000 / [string length $line]}]
set body [string repeat $line $n]
set load [lindex [time {.t insert end $body} 1] 0]
update
set times {}
for {set k 0} {$k < 200} {incr k} {
    .t yview scroll 3 units
    lappend times [lindex [time {update} 1] 0]
}
set times [lsort -integer $times]
puts [format "text %d MB: load %.0f ms, step median %.3f ms, p95 %.3f ms" $mb [expr {$load / 1000.0}] [expr {[lindex $times 100] / 1000.0}] [expr {[lindex $times 190] / 1000.0}]]
exit
