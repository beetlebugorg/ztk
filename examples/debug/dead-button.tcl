# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A button that does nothing: a click on Add does not count.
# ztk::tree shows the widgets at the place of the click, and
# ztk::debug click shows where the click went.
# Use: ztk --headless dead-button.tcl ?fix?
set count 0
wm title . Counter
label .n -textvariable count -font {Helvetica 20}
button .add -text Add -command {incr count}
pack .n .add -padx 20 -pady 8
# A banner for messages, placed over the bottom of the window.
frame .banner -background #fde68a
place .banner -relx 0 -rely 1 -anchor sw -relwidth 1 -height 28
if {[lindex $argv 0] eq "fix"} {
    place configure .banner -height 6
}
update

# Click the center of Add, as a person does.
foreach row [ztk::tree .] {
    lassign $row path class x y w h mapped
    if {$path eq ".add"} { set cx [expr {$x + $w / 2}]; set cy [expr {$y + $h / 2}] }
}
ztk::debug trace start -kinds {event command}
ztk::inject . motion $cx $cy
ztk::inject . press 1 $cx $cy
ztk::inject . release 1 $cx $cy
update
puts "count $count"
foreach r [ztk::debug trace records] {
    set what [dict getdef $r event [dict getdef $r script {}]]
    puts "[dict get $r kind] [dict get $r widget] $what"
}

# Which widgets have the point of the click?
foreach row [ztk::tree .] {
    lassign $row path class x y w h mapped
    if {$mapped && $cx >= $x && $cx < $x + $w && $cy >= $y && $cy < $y + $h} {
        puts "at $cx,$cy: $path $class $x $y $w $h"
    }
}
exit
