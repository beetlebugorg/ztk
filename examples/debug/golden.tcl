# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A test that compares a window with a golden picture, with a tolerance
# for small changes of color, such as the edges of text.
# Use: ztk --headless golden.tcl ?update|bug?
# update writes the golden picture again. bug adds the change of
# visual-diff.tcl, and the test fails.
set golden [file join [file dirname [info script]] golden-order.png]
source [file join [file dirname [info script]] order.tcl]
if {[lindex $argv 0] eq "bug"} { grid configure .f.e2 -padx {6 0} }
update
set now [ztk::snapshot .]

if {[lindex $argv 0] eq "update"} {
    set f [open $golden wb]
    puts -nonewline $f [binary decode base64 $now]
    close $f
    puts "wrote $golden"
    exit
}

# Show the golden picture in a label of its own toplevel and mark it.
# Then show the new picture in the same label and diff the two.
set f [open $golden rb]
image create photo pic -data [read $f]
close $f
toplevel .cmp
label .cmp.pic -image pic -borderwidth 0 -padx 0 -pady 0
pack .cmp.pic
update
ztk::debug mark golden .cmp
pic configure -data $now
update
set d [ztk::debug diff golden -tolerance 24]
if {[dict get $d pixels] == 0 && ![dict exists $d size]} {
    puts "ok: the window equals golden-order.png"
} else {
    puts "FAIL: [ztk::debug changes golden]"
    exit 1
}
exit
