# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 8. Know: a dashboard. A concept mock-up: it looks like an app and only
# plays a demo.

proc sceneDash {} {
    set c [stage #0f172a]
    $c create text 40 40 -anchor w -text "Revenue  -  Live" -fill white -font {Helvetica 22 bold}
    foreach {lbl goal col x} {"Revenue" 2480000 #38bdf8 40 "Users" 184320 #a78bfa 340 "Orders" 39211 #34d399 640 "Uptime" 9999 #fbbf24 940} {
        $c create rectangle $x 80 [expr {$x+280}] 190 -fill #1e293b -outline ""
        $c create text [expr {$x+20}] 105 -anchor w -text $lbl -fill #94a3b8 -font {Helvetica 13 bold}
        $c create text [expr {$x+20}] 150 -anchor w -text 0 -fill $col -font {Helvetica 32 bold} -tags kpi$lbl
    }
    $c create rectangle 40 220 820 690 -fill #1e293b -outline ""
    for {set g 0} {$g < 5} {incr g} { $c create line 70 [expr {260 + $g*100}] 800 [expr {260 + $g*100}] -fill #334155 }
    $c create rectangle 850 220 1220 690 -fill #1e293b -outline ""
    for {set i 0} {$i < 7} {incr i} { $c create rectangle [expr {880 + $i*48}] 660 [expr {912 + $i*48}] 660 -fill [hsv [expr {0.55 + $i*0.05}] 0.6 0.95] -outline "" -tags bar$i }
    set ::dpts {}
    dashAnim $c 0
}
proc dashAnim {c n} {
    set t [expr {min(1.0, $n / 80.0)}]
    set e [expr {1 - pow(1 - $t, 3)}]
    foreach {lbl goal} {Revenue 2480000 Users 184320 Orders 39211} {
        set v [expr {int($goal * $e)}]
        $c itemconfigure kpi$lbl -text [expr {$lbl eq "Revenue" ? "\$[format %.2f [expr {$v/1e6}]]M" : [regsub -all {\d(?=(\d{3})+$)} $v {&,}]}]
    }
    $c itemconfigure kpiUptime -text [format %.2f%% [expr {99.99 * $e}]]
    if {$n <= 72} {
        lappend ::dpts [expr {70 + $n * 10}] [expr {640 - 300 * $n / 72.0 - 60 * sin($n * 0.3)}]
        $c delete line
        if {[llength $::dpts] >= 4} {
            $c create line $::dpts -fill #38bdf8 -width 4 -smooth 1 -tags line
            $c create oval [expr {[lindex $::dpts end-1]-7}] [expr {[lindex $::dpts end]-7}] [expr {[lindex $::dpts end-1]+7}] [expr {[lindex $::dpts end]+7}] -fill white -outline #38bdf8 -width 3 -tags line
        }
    }
    foreach i {0 1 2 3 4 5 6} h {180 260 220 340 300 390 420} { $c coords bar$i [expr {880 + $i*48}] [expr {660 - $h * $e}] [expr {912 + $i*48}] 660 }
    later 16 [list dashAnim $c [incr n]]
}
