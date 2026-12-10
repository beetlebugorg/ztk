# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A visual diff of a layout change: the order form of order.tcl before
# and after a change of the padding of one field. The diff gives the
# region of the changed pixels and the widgets that moved.
# Use: ztk --headless visual-diff.tcl ?FOLDER?
# With FOLDER, the script also writes before.png, after.png, and diff.png.
source [file join [file dirname [info script]] order.tcl]
update
set dir [lindex $argv 0]
if {$dir ne ""} { set before [ztk::snapshot .] }
ztk::debug mark before

# The change under test: more padding at the left of Quantity.
grid configure .f.e2 -padx {6 0}
update
set d [ztk::debug diff before -image]
foreach key {pixels box size} {
    if {[dict exists $d $key]} { puts "$key [dict get $d $key]" }
}
foreach item [dict get $d moved] { puts "moved $item" }
if {$dir ne ""} {
    foreach {name data} [list before $before after [ztk::snapshot .] diff [dict get $d image]] {
        set f [open [file join $dir $name.png] wb]
        puts -nonewline $f [binary decode base64 $data]
        close $f
    }
}
exit
