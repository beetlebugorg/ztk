# The app of tests/ios-device.sh: ztcl::device on the iOS Simulator. Each
# line starts with "device ", and the last one is "device: done".
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
label .l -text "device test"
pack .l
proc out {args} {puts "device [join $args]"}
foreach cmd {battery network {haptic light} {haptic success} {vibrate 100}} {
    if {[catch {ztcl::device {*}$cmd} r]} {set r "error $r"}
    out [lindex $cmd 0] $r
}
set got {}
proc reading {what d} {
    out watch $what $d
    lappend ::got $what
    if {[llength $::got] == 2} {set ::all 1}
}
set hb [ztcl::device watch battery -command {reading battery}]
set hn [ztcl::device watch network -command {reading network}]
after 5000 {set ::all 0}
vwait ::all
ztcl::device cancel $hb
ztcl::device cancel $hn
out cancel ok
puts "device: done"
exit
